import { Sequencer, WorkletSynthesizer } from 'spessasynth_lib';

let context, synth, sequencer, masterGain;
let defaultLoaded = false, customLoaded = false, pendingSongChange;
let auditionNote, auditionTimer, lastAuditionProgram = null, looping = true;
const eventCounts = {}, recentEvents = [], soundBankErrors = [];

function recordEvent(name, detail = '') {
  eventCounts[name] = (eventCounts[name] || 0) + 1;
  if (recentEvents.length >= 40) recentEvents.shift();
  recentEvents.push({ at: new Date().toISOString(), name, detail: String(detail) });
}
function decodeBase64(value) {
  const binary = atob(value), bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}
function assertSoundFontBuffer(buffer, label) {
  if (!(buffer instanceof ArrayBuffer) || buffer.byteLength < 12) {
    throw new Error(label + ' is empty or too small to be a SoundFont.');
  }
  const header = new Uint8Array(buffer, 0, 12);
  const riff = String.fromCharCode(...header.slice(0, 4));
  const form = String.fromCharCode(...header.slice(8, 12));
  if (riff !== 'RIFF' || form !== 'sfbk') {
    throw new Error(label + ' is not a valid RIFF SoundFont (expected RIFF/sfbk header).');
  }
}

function presetSnapshot() {
  const presets = synth?.soundBankManager?.presetList || synth?.presetList || [];
  return presets.map(p => ({ name: p.name, program: p.program, bankMSB: p.bankMSB || 0, bankLSB: p.bankLSB || 0, isDrum: p.isDrum === true }));
}
function currentState() {
  return {
    contextState: context?.state ?? 'uninitialized',
    sampleRate: context?.sampleRate ?? null,
    baseLatency: context?.baseLatency ?? null,
    outputLatency: context?.outputLatency ?? null,
    crossOriginIsolated: globalThis.crossOriginIsolated === true,
    sharedArrayBufferAvailable: typeof SharedArrayBuffer !== 'undefined',
    audioWorkletAvailable: Boolean(context?.audioWorklet),
    synthReady: Boolean(synth),
    soundFontDefaultLoaded: defaultLoaded,
    soundFontCustomLoaded: customLoaded,
    voiceCount: synth?.voiceCount ?? null,
    lastAuditionProgram,
    playing: Boolean(sequencer && !sequencer.paused && !sequencer.isFinished),
    paused: sequencer?.paused ?? true,
    looping,
    currentTime: sequencer?.currentTime ?? 0,
    duration: sequencer?.duration ?? 0,
    songFinished: sequencer?.isFinished ?? false,
    presetCount: presetSnapshot().length,
    eventCounts: { ...eventCounts },
    soundBankErrors: [...soundBankErrors]
  };
}
async function ensureSynth() {
  if (synth) return;
  const Ctor = globalThis.AudioContext || globalThis.webkitAudioContext;
  if (!Ctor) throw new Error('Web Audio API is not available in this browser.');
  context = new Ctor({ latencyHint: 'interactive' });
  try {
    await context.audioWorklet.addModule(new URL('./spessasynth_processor.min.js', import.meta.url));
    synth = new WorkletSynthesizer(context);
    masterGain = context.createGain();
    masterGain.gain.value = 1;
    synth.connect(masterGain);
    masterGain.connect(context.destination);
    await synth.isReady;
    sequencer = new Sequencer(synth);
    sequencer.autoNextSong = false;
    sequencer.eventHandler.addEvent('songChange', 'luma-audio', () => {
      recordEvent('songChange');
      if (pendingSongChange) { pendingSongChange.resolve(); pendingSongChange = undefined; }
    });
    sequencer.eventHandler.addEvent('songEnded', 'luma-audio', () => recordEvent('songEnded'));
    synth.eventHandler.addEvent('soundBankError', 'luma-audio', error => {
      const message = error?.message || String(error);
      soundBankErrors.push(message);
      if (soundBankErrors.length > 12) soundBankErrors.shift();
      recordEvent('soundBankError', message);
    });
    synth.eventHandler.addEvent('noteOn', 'luma-audio', event => recordEvent('noteOn', event?.midiNote ?? event?.note ?? ''));
    synth.eventHandler.addEvent('noteOff', 'luma-audio', () => recordEvent('noteOff'));
    recordEvent('synthReady', 'WorkletSynthesizer');
  } catch (error) {
    try { synth?.destroy(); } catch (_) {}
    try { if (context && context.state !== 'closed') await context.close(); } catch (_) {}
    context = synth = sequencer = masterGain = undefined;
    throw error;
  }
}
async function ensureDefaultSoundFont(url) {
  await ensureSynth();
  if (defaultLoaded) return;
  const response = await fetch(new URL(url, document.baseURI), { cache: 'force-cache' });
  if (!response.ok) throw new Error('Default SoundFont request failed: HTTP ' + response.status);
  const buffer = await response.arrayBuffer();
  assertSoundFontBuffer(buffer, 'GeneralUser GS 2.0.3');
  const byteLength = buffer.byteLength;
  await synth.soundBankManager.addSoundBank(buffer, 'luma-default');
  await synth.isReady;
  defaultLoaded = true;
  recordEvent('defaultSoundFontLoaded', 'bytes=' + byteLength);
}
function makeSongChangePromise() {
  if (pendingSongChange) pendingSongChange.reject(new Error('A newer MIDI load superseded the previous load.'));
  return new Promise((resolve, reject) => {
    const entry = {
      resolve: () => {
        clearTimeout(timeout);
        if (pendingSongChange === entry) pendingSongChange = undefined;
        resolve();
      },
      reject: error => {
        clearTimeout(timeout);
        if (pendingSongChange === entry) pendingSongChange = undefined;
        reject(error);
      }
    };
    const timeout = setTimeout(() => {
      if (pendingSongChange === entry) entry.reject(new Error('SpessaSynth did not confirm the loaded MIDI sequence within 10 seconds.'));
    }, 10000);
    pendingSongChange = entry;
  });
}
function stopAudition() {
  if (auditionTimer) clearTimeout(auditionTimer);
  auditionTimer = undefined;
  if (auditionNote !== undefined && synth) synth.noteOff(15, auditionNote);
  auditionNote = undefined;
}
async function invokeObject(action, rawPayload) {
  try {
    const payload = rawPayload
      ? (typeof rawPayload === 'string' ? JSON.parse(rawPayload) : rawPayload)
      : {};
    switch (action) {
      case 'prepare':
        await ensureSynth();
        return { ok: true, state: currentState() };
      case 'resume': {
        await ensureSynth();
        await context.resume();
        recordEvent('contextResumed', context.state);
        return { ok: true, state: currentState() };
      }
      case 'loadDefaultSoundFont':
        await ensureDefaultSoundFont(payload.url);
        return { ok: true, name: 'GeneralUser GS 2.0.3', presets: presetSnapshot() };
      case 'loadCustomSoundFont': {
        await ensureSynth();
        const buffer = decodeBase64(payload.bytesBase64);
        assertSoundFontBuffer(buffer, 'Custom SoundFont');
        const byteLength = buffer.byteLength;
        await synth.soundBankManager.addSoundBank(buffer, 'luma-custom');
        synth.soundBankManager.priorityOrder = ['luma-custom', 'luma-default'];
        await synth.isReady;
        customLoaded = true;
        recordEvent('customSoundFontLoaded', 'bytes=' + byteLength);
        return { ok: true, name: 'Custom SoundFont', presets: presetSnapshot() };
      }
      case 'clearCustomSoundFont':
        if (customLoaded) { await synth.soundBankManager.deleteSoundBank('luma-custom'); customLoaded = false; }
        synth.soundBankManager.priorityOrder = ['luma-default'];
        recordEvent('customSoundFontCleared');
        return { ok: true, presets: presetSnapshot() };
      case 'loadMidi': {
        await ensureSynth();
        sequencer.pause();
        const loaded = makeSongChangePromise();
        const bytes = decodeBase64(payload.midiBase64);
        try {
          sequencer.loadNewSongList([{ binary: bytes, fileName: 'luma-arrangement.mid' }]);
          await loaded;
        } catch (error) {
          if (pendingSongChange) pendingSongChange.reject(error);
          throw error;
        }
        looping = payload.looping === true;
        sequencer.loopCount = looping ? Infinity : 0;
        sequencer.currentTime = Math.max(0, Number(payload.startSeconds) || 0);
        recordEvent('midiLoaded', 'bytes=' + bytes.byteLength);
        return { ok: true, state: currentState() };
      }
      case 'play':
        await ensureSynth();
        await context.resume();
        sequencer.play();
        recordEvent('play');
        return { ok: true, state: currentState() };
      case 'pause':
        if (sequencer) sequencer.pause();
        recordEvent('pause');
        return { ok: true, currentTime: sequencer?.currentTime ?? 0, state: currentState() };
      case 'stop':
        if (sequencer) { sequencer.pause(); sequencer.currentTime = 0; }
        synth?.stopAll(true);
        stopAudition();
        recordEvent('stop');
        return { ok: true, state: currentState() };
      case 'setMasterVolume': {
        if (!masterGain) return { ok: true };
        const volume = Math.max(0, Math.min(1, Number(payload.volume) || 0));
        masterGain.gain.setTargetAtTime(volume, context.currentTime, 0.012);
        return { ok: true };
      }
      case 'setTrackMix':
        for (const item of payload.channels || []) {
          const channel = Number(item.channel);
          synth.controllerChange(channel, 7, Math.max(0, Math.min(127, Number(item.volume) || 0)));
          synth.controllerChange(channel, 10, Math.max(0, Math.min(127, Number(item.pan) || 64)));
        }
        recordEvent('trackMixUpdated', 'channels=' + (payload.channels || []).length);
        return { ok: true };
      case 'audition':
        stopAudition();
        await context.resume();
        auditionNote = Number(payload.midi);
        synth.controllerChange(15, 0, Number(payload.bankMSB) || 0);
        synth.controllerChange(15, 32, Number(payload.bankLSB) || 0);
        lastAuditionProgram = Number(payload.program) || 0;
        synth.programChange(15, lastAuditionProgram);
        synth.controllerChange(15, 7, Math.round(Math.max(0, Math.min(1, Number(payload.volume) || 0)) * 127));
        synth.noteOn(15, auditionNote, 100);
        auditionTimer = setTimeout(() => {
          if (auditionNote !== undefined) { synth.noteOff(15, auditionNote); auditionNote = undefined; }
        }, 650);
        recordEvent('audition', 'midi=' + auditionNote + ',program=' + (Number(payload.program) || 0));
        return { ok: true };
      case 'stopAudition':
        stopAudition();
        return { ok: true };
      case 'diagnostics': {
        const before = currentState();
        await context.resume();
        synth.programChange(15, 0);
        synth.noteOn(15, 60, 90);
        await new Promise(resolve => setTimeout(resolve, 320));
        synth.noteOff(15, 60);
        await new Promise(resolve => setTimeout(resolve, 80));
        recordEvent('diagnosticProbeCompleted');
        return { ok: true, state: { ...before, afterProbe: currentState() }, events: [...recentEvents] };
      }
      case 'destroy':
        stopAudition();
        if (sequencer) sequencer.pause();
        if (synth) synth.destroy();
        if (context && context.state !== 'closed') await context.close();
        context = synth = sequencer = masterGain = undefined;
        defaultLoaded = customLoaded = false;
        recordEvent('destroyed');
        return { ok: true };
      default:
        throw new Error('Unknown SpessaSynth bridge action: ' + action);
    }
  } catch (error) {
    recordEvent('error:' + action, error?.message || error);
    return { ok: false, error: error?.stack || error?.message || String(error) };
  }
}
async function invoke(action, payload) {
  return JSON.stringify(await invokeObject(action, payload));
}

globalThis.LumaSpessa = { invoke, state: () => JSON.stringify(currentState()) };
