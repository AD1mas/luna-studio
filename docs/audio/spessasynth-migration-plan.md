# SpessaSynth audio migration plan

## Goal

Replace the current Flutter Web audio execution path that depends on SoLoud's multithreaded WASM/cross-origin isolation with a browser-native audio architecture based on SpessaSynth, while preserving Luma Studio's existing music-generation model and keeping Android on its current native audio backend initially.

The primary product requirement is that synthesis and audio rendering run in the browser's AudioWorklet thread, independently of Flutter's UI thread, and that a complete arrangement can play as simultaneous, independently controlled musical parts (melody, chords, bass, and percussion).

## Architecture principles

- Keep `GenrePatternGenerator` as Luma's music-generation layer.
- Keep `MusicArrangement` as the canonical, platform-independent source of musical data.
- Keep Luma's track identity, instrument catalog, arrangement format, tempo, meter, ticks, loop points, and editing semantics independent from SpessaSynth.
- Add an adapter boundary between Dart/Luma and the JavaScript SpessaSynth API. Do not let SpessaSynth classes leak into the domain model.
- Use SpessaSynth `WorkletSynthesizer` plus its MIDI `Sequencer` for browser playback. The synthesis/rendering runs in AudioWorklet, separate from Flutter's UI thread; do not add WorkerSynthesizer complexity unless real device tests justify it.
- Bundle GeneralUser GS 2.0.3 as the default SF2 bank, pin its source revision and SHA-256, and lazy-load it on first audio use. Keep its license alongside the asset.
- Convert `MusicArrangement` to Standard MIDI File format 1 using Luma's PPQ and tempo/meter metadata. Keep this conversion in a tested Dart codec, independent of SpessaSynth.
- Keep the Android native backend unchanged during the initial migration.
- Prefer adapting existing components over rewriting working music-generation logic.
- Remove legacy audio paths only after equivalent behavior is demonstrated and regression-tested.

## Phase 0 — Restore ordinary hosting isolation policy (completed in this PR branch)

- The global `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` headers have been removed from Firebase Hosting.
- Preserve the existing Cache-Control header and Hosting rewrites.
- Verify the deployed response headers no longer enable cross-origin isolation.
- Verify `crossOriginIsolated` is false in the browser.
- Re-test Firebase initialization and Google sign-in/redirect flows on the deployed Hosting site.
- Confirm no unrelated Hosting behavior or static asset caching configuration changed.

Acceptance criteria:
- Firebase Hosting no longer sends the two global isolation headers.
- Firebase initialization completes without the previous timeout.
- Google authentication/redirect recovery still works.
- This phase does not introduce a replacement audio engine yet; the current SoLoud web multithreaded path may no longer initialize until the later audio migration. Treat that as an expected intermediate state and do not reintroduce global isolation headers to work around it.

## Phase 1 — MIDI bridge and SpessaSynth integration

Build the replacement directly behind the web audio adapter; the existing arrangement model and Android backend remain intact.

- Integrate a pinned `spessasynth_lib` version and its matching `spessasynth_core` dependency.
- Start with `WorkletSynthesizer` and GeneralUser GS 2.0.3 (SF2); do not begin with WorkerSynthesizer or SF3.
- Verify AudioWorklet operation without COOP/COEP, SharedArrayBuffer, or WASM pthreads in the actual production build.
- Load one SoundFont and verify readiness, audio output, lifecycle, and disposal.
- Play simultaneous independent parts: melody, chords, bass, kick, snare, closed hi-hat, and open hi-hat.
- Verify multiple melodic notes/chords overlap correctly and drum notes use the intended drum mapping/channel arrangement.
- Test independent program changes, channel volume, mute/solo, pan, sustain/controllers, and note termination.
- Measure behavior under UI-thread load/freeze and confirm already-loaded sequenced playback continues.
- Test loop boundaries, seek, pause/resume, tempo changes, and arrangements with dense note events.
- Test on desktop Chromium, Firefox, and Android Chrome; record Safari/iOS status separately.
- Measure CPU, memory, voice count, latency, glitches, and SoundFont loading time on a lower-powered Android device.

Acceptance criteria:
- The full multi-part arrangement plays simultaneously without audible dropouts on agreed baseline devices.
- Playback continues during a simulated Flutter/main-thread stall once the sequence is loaded.
- No cross-origin isolation or SharedArrayBuffer requirement is introduced.
- Loop, seek, tempo, pause/resume, and track controls behave consistently with Luma's current semantics.
- Limitations and supported browser/device matrix are documented before production migration proceeds.

## Phase 2 — Luma-to-SpessaSynth adapter

- Define a narrow adapter API for initialization, SoundFont loading, instrument/program assignment, playback, transport, track controls, and disposal.
- Convert `MusicArrangement` into a Standard MIDI File through `ArrangementMidiCodec`, without changing the canonical arrangement model.
- Preserve Luma's tick resolution (currently 960 PPQ) and map tempo/time-signature data correctly.
- Map each Luma track to a MIDI channel/program deliberately. The current model has one percussion track mapped to GM channel 10 (zero-based 9); fail explicitly if multiple independently mixed percussion tracks are introduced until a multi-kit routing strategy is implemented.
- Preserve note velocity, duration, overlaps, note-off behavior, controllers, and track ordering.
- Translate loop start/end ticks and verify exact boundary behavior (including notes crossing loop boundaries).
- Keep UI playhead/position updates separate from the audio event scheduler; use Sequencer time/state as the playback clock where appropriate.
- Avoid duplicate scheduling: Flutter/Dart must not continue scheduling every note when SpessaSynth Sequencer owns sequence execution.
- Keep diagnostics at the adapter boundary so backend failures are observable without coupling UI to library internals.

## Phase 3 — Web playback migration

- Replace the SoLoud-based web SoundFont playback implementation with the SpessaSynth adapter.
- Preserve the public backend contract used by the rest of Luma wherever practical.
- Keep Android on the existing native SoLoud implementation.
- Preserve track volume, mute, solo, instrument selection, SoundFont selection, and transport behavior.
- Review procedural strumming and synthetic drum paths; decide which remain special Luma-generated voices and which should become sequenced MIDI events.
- Verify initialization, user-gesture/audio-context resume, loading states, error handling, and disposal.
- Keep a temporary fallback or feature switch during validation if it can be implemented without retaining cross-origin isolation requirements.

## Phase 4 — Unify rendering and export

Audit these existing paths before removing or merging anything:
- `ArrangementAudioBackend`
- `SoundFontBank`
- `ArrangementTransport`
- `ArrangementPcmRenderer`
- `BackingTrackEngine`
- procedural strumming and synthetic drum generation

Goals:
- Avoid multiple independent implementations of the same synthesis behavior.
- Make live playback and exported audio use the same instruments, SoundFont data, note interpretation, and effect settings where feasible.
- Evaluate SpessaSynth offline rendering and split-channel rendering for WAV export and stems.
- Preserve a Luma-owned export contract so library-specific output types do not leak into the app.
- Do not delete the procedural renderer or backing-track engine until all current call sites and product behaviors are accounted for.

## Phase 5 — Performance, compatibility, and hardening

- Establish polyphony and voice limits appropriate for desktop and mobile.
- Profile large SoundFonts, memory use, loading, and simultaneous effects.
- Compare WorkletSynthesizer and WorkerSynthesizer only if the Worklet path fails a concrete requirement; do not assume more threads means better real-time stability.
- Test Chromium SF3 limitations and decide whether SF2 should be the default web format.
- Verify browser autoplay/user-gesture rules and AudioContext lifecycle.
- Pin dependency versions and review upstream release notes before upgrades.
- Add regression tests for MIDI conversion, channel mapping, drum mapping, loop boundaries, tempo changes, mute/solo, and export consistency.
- Document supported browsers and known limitations.

## Phase 6 — Remove obsolete web audio code

Only after the replacement is proven:
- Remove obsolete SoLoud web-specific initialization and scheduling code.
- Remove duplicate web SoundFont playback paths.
- Remove redundant timers, voice queues, and note cursors that are superseded by Sequencer.
- Consolidate rendering/export paths where equivalence has been demonstrated.
- Retain the Android native backend and shared Luma music domain model.
- Update dependency declarations and documentation based on actual remaining platform usage.

## Risks and explicit non-goals

- SpessaSynth is an external dependency with a relatively small maintainer community; isolate it behind an adapter and pin versions.
- AudioWorklet provides a separate audio rendering thread, not automatic multi-core synthesis.
- WorkerSynthesizer may introduce additional scheduling/stability trade-offs on weaker devices.
- Multiple drum tracks may require deliberate MIDI channel/routing design because standard General MIDI percussion conventionally uses channel 10.
- Safari/iOS compatibility must be tested rather than assumed.
- Do not rewrite `GenrePatternGenerator` or the arrangement domain model merely to fit the library.
- Do not introduce a separate authentication domain, server bridge, or alternate auth architecture.
- Do not restore global COOP/COEP headers to make the old multithreaded web audio path work.
- Do not merge or deploy this migration automatically; validate each phase independently.

## First implementation sequence

1. Remove global COOP/COEP headers from Firebase Hosting (Phase 0).
2. Deploy that Hosting configuration and verify Firebase Auth.
3. Build the isolated SpessaSynth multi-part playback prototype.
4. Decide whether to proceed based on the prototype's compatibility and performance results.
