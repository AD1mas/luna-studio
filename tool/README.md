# Web audio development

Node.js 22 or newer and Flutter must be available on PATH.

Prepare the local SpessaSynth bundle, AudioWorklet processor, and checksum-verified GeneralUser GS assets:

```sh
npm run prepare:web-audio
```

Start Flutter Web with preparation performed automatically:

```sh
npm run web -- run -d chrome
```

Build Web through the same preparation path:

```sh
npm run web -- build --release
```

The preparation implementation is `tool/prepare_web_audio.mjs`. It is shared by local development and GitHub Actions; it does not require Bash, curl, or sha256sum. Dependencies are installed from the committed npm lockfile only when the pinned versions are not already present. SoundFont and license downloads are pinned to a source revision and SHA-256 verified before being written to the Web asset folders.

CI invokes `npm run prepare:web-audio` before analysis, tests, and the Flutter Web build.
