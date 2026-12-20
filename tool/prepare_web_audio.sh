#!/usr/bin/env bash
set -euo pipefail

SPESSA_VERSION="4.4.13"
GENERALUSER_REVISION="684543d5e5efaef08d02be50dcda8d552478fa60"
GENERALUSER_SHA256="9575028c7a1f589f5770fccc8cff2734566af40cd26ed836944e9a5152688cfe"
GENERALUSER_LICENSE_SHA256="7b32efefdf95ce38a043799f0659853ddc00fbaa14d8c50f0aca16b9b8b405be"

npm install --no-audit --no-fund --no-package-lock
mkdir -p web/assets/audio web/assets/soundfonts

./node_modules/.bin/esbuild tool/audio/spessa_bridge.js \
  --bundle --minify --format=esm --platform=browser \
  --outfile=web/assets/audio/spessa_bridge.js

cp "node_modules/spessasynth_lib/dist/spessasynth_processor.min.js" \
  web/assets/audio/spessasynth_processor.min.js

curl --fail --location --retry 3 \
  "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/${GENERALUSER_REVISION}/GeneralUser-GS.sf2" \
  --output web/assets/soundfonts/generaluser-gs-2.0.3.sf2
echo "${GENERALUSER_SHA256}  web/assets/soundfonts/generaluser-gs-2.0.3.sf2" | sha256sum --check

curl --fail --location --retry 3 \
  "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/${GENERALUSER_REVISION}/documentation/LICENSE.txt" \
  --output web/assets/soundfonts/GENERALUSER-LICENSE.txt
echo "${GENERALUSER_LICENSE_SHA256}  web/assets/soundfonts/GENERALUSER-LICENSE.txt" | sha256sum --check

printf 'Prepared SpessaSynth %s and GeneralUser GS at %s\n' \
  "${SPESSA_VERSION}" "${GENERALUSER_REVISION}"
