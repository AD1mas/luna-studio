# SpessaSynth audio migration

## Product priority

Luma Studio is Web-first. SpessaSynth `WorkletSynthesizer` performs synthesis and audio rendering in the browser's AudioWorklet. Its `Sequencer` schedules MIDI events on the browser JavaScript main thread and dispatches them to the worklet; this migration intentionally does not add a separate sequencer Worker. SoLoud and `soundfont_kit` are removed completely; there is no retained SoLoud path on Android or Web.

The UI is intentionally kept stable during this migration. Existing play/stop/pause, mixer, instrument selection, fretboard audition, and diagnostic surfaces continue to call the Luma-owned adapter.

## Architecture

- `MusicArrangement` and `GenrePatternGenerator` remain the canonical musical model and generator.
- `ArrangementMidiCodec` converts arrangements into SMF format 1; SpessaSynth is an execution backend, not the source of truth.
- Each active Luma track receives its own MIDI port. This allows independent controllers and gives each percussion track its own channel 10 (zero-based channel 9), without collapsing multiple drum tracks onto one mixer channel.
- SpessaSynth `Sequencer` owns note scheduling and playback timing. Dart does not run a note scheduler; the Sequencer's JavaScript scheduling remains on the browser main thread, while DSP and audio rendering run in AudioWorklet. This is the accepted initial trade-off instead of the more complex `WorkerSynthesizer`/worker-sequencer architecture.
- GeneralUser GS 2.0.3 is the built-in default SF2 bank. It is fetched from a pinned source revision during build, SHA-256 verified, included in Hosting output, and loaded lazily on first audio use.
- Custom SF2/SF3 files can be loaded through the existing SoundFont picker. Preset bank MSB, bank LSB, and program are preserved in MIDI.
- The bridge is bundled locally with esbuild; neither runtime code nor the SoundFont depends on a CDN.
- AudioWorklet does not require COOP/COEP or SharedArrayBuffer. Firebase Hosting must not restore those global headers.

## Current implementation contract

The Flutter adapter provides lazy synth preparation and default SoundFont loading; fretboard audition uses GM Nylon Guitar (program 24) independently of the melody track preset; arrangement playback, pause, stop, seek-by-restart, loop and non-loop modes; simultaneous bass, harmony, melody, percussion, and additional independent tracks; track volume, mute, solo, master volume and MIDI channel control; fretboard note audition on a dedicated channel; custom SoundFont import, preset selection and clearing; bounded diagnostic history with AudioContext, AudioWorklet, voice, SoundFont, sequencer and error information.

## Platform status

Web is the primary supported live synthesis target. Non-Web builds compile against an explicit unsupported adapter while the Web engine is completed and validated; no legacy SoLoud engine or dependency is retained. A separate native implementation can be evaluated later without changing the arrangement model or the Web backend.

## Build and validation

`tool/prepare_web_audio.mjs` installs pinned `spessasynth_lib` 4.4.13, its required `spessasynth_core` 4.4.16, and esbuild, bundles the bridge, copies the matching AudioWorklet processor, downloads GeneralUser GS from a pinned commit, and verifies both SoundFont and license hashes.

Local development and CI share the cross-platform Node.js preparation command `npm run prepare:web-audio`. Use `npm run web -- run -d chrome` to prepare assets automatically before Flutter Web. The preparation script installs pinned npm dependencies when needed, bundles the bridge, copies the processor, downloads the SoundFont and license, and verifies SHA-256 hashes. CI runs the same command and verifies every generated asset exists; Dart formatting, analysis, and all Flutter tests; a complete Flutter Web build and Hosting artifact packaging; and a check that COOP/COEP headers and SoLoud bootstrap references remain absent.

Do not merge or deploy automatically. The PR is ready for user testing only after the complete replacement is implemented and CI is green. The first real browser playback test is the user's feedback stage, not a substitute for static and automated validation.
