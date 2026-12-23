#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin ]]; then
  echo 'A compilação do iPhone exige macOS com Xcode. Nenhum instalador foi gerado.' >&2
  exit 2
fi
command -v xcodebuild >/dev/null
command -v xcodegen >/dev/null
source scripts/selecionar-xcode.sh
xcodegen generate
aparelho=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(x["udid"] for k,v in d["devices"].items() if "iOS" in k for x in v if x["name"].startswith("iPhone")))')
xcodebuild -project DeixaComigo.xcodeproj -scheme DeixaComigo \
  -destination "platform=iOS Simulator,id=$aparelho" \
  -derivedDataPath build -resultBundlePath build/Verificacao.xcresult \
  -skip-testing:DeixaComigoUITests/AvisoDaIaTests \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
# Os avisos na tela do iPhone têm ensaio próprio, com fotos (.github/workflows/ensaio-avisos.yml).
# Compila para aparelho real; o IPA de saída será assinado na conta do dono.
xcodebuild -project DeixaComigo.xcodeproj -scheme DeixaComigo \
  -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build
python3 scripts/conferir-app.py build/Build/Products/Release-iphoneos/DeixaComigo.app
python3 scripts/empacotar-ipa.py build/Build/Products/Release-iphoneos/DeixaComigo.app \
  build/entrega/DeixaComigo-iPhone-sem-assinatura.ipa
