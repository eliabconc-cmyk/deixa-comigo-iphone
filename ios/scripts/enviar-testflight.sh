#!/usr/bin/env bash
# Assina na conta paga do titular e envia uma versão ao TestFlight.
# Não publica na App Store: a versão só aparece para os testadores internos.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin ]]; then
  echo 'O envio ao TestFlight exige macOS com Xcode.' >&2
  exit 2
fi
: "${ASC_KEY_ID:?falta ASC_KEY_ID}" "${ASC_ISSUER_ID:?falta ASC_ISSUER_ID}"
: "${ASC_KEY_P8:?falta ASC_KEY_P8}" "${APPLE_TEAM_ID:?falta APPLE_TEAM_ID}"
command -v xcodegen >/dev/null
source scripts/selecionar-xcode.sh

pasta_chave=$(mktemp -d)
trap 'rm -rf "$pasta_chave"' EXIT
chave="$pasta_chave/AuthKey_${ASC_KEY_ID}.p8"
(umask 077; printf '%s\n' "$ASC_KEY_P8" > "$chave")

# Número da versão sempre crescente: o da execução da CI, ou a hora em uso manual.
numero="${NUMERO_BUILD:-${GITHUB_RUN_NUMBER:-$(date +%s)}}"
auth=(-allowProvisioningUpdates
  -authenticationKeyPath "$chave"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID")

xcodegen generate
rm -rf build/DeixaComigo.xcarchive build/envio
# Monta sem assinar: assinar no archive pede perfil de desenvolvimento, que exige um
# iPhone cadastrado na equipe. A assinatura de distribuição sai na exportação (nuvem).
xcodebuild -project DeixaComigo.xcodeproj -scheme DeixaComigo \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/DeixaComigo.xcarchive \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGNING_ALLOWED=NO \
  CURRENT_PROJECT_VERSION="$numero" archive

app=build/DeixaComigo.xcarchive/Products/Applications/DeixaComigo.app
python3 scripts/conferir-app.py "$app" "$numero"

# O archive sai sem assinatura, e sem assinatura o iOS perde as permissões do app (avisos da Apple e o estilo
# de mensagem com a foto, DC 4632). Assina localmente (ad hoc) com elas para a exportação mantê-las.
cat > build/permissoes.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>aps-environment</key><string>production</string>
  <key>com.apple.developer.usernotifications.communication</key><true/>
  <key>keychain-access-groups</key><array><string>${APPLE_TEAM_ID}.br.deixacomigo.app</string></array>
</dict>
</plist>
PLIST
# Cartão, Compartilhar e Widgets leem o login do painel pelo mesmo grupo do Keychain (DC 4637).
cat > build/permissoes-extensao.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>keychain-access-groups</key><array><string>${APPLE_TEAM_ID}.br.deixacomigo.app</string></array>
</dict>
</plist>
PLIST
for ext in "$app"/PlugIns/*.appex; do
  case "$(basename "$ext")" in
    Cartao.appex|Compartilhar.appex|Widgets.appex) codesign --force --sign - --entitlements build/permissoes-extensao.plist "$ext" ;;
    *) codesign --force --sign - "$ext" ;;
  esac
done
codesign --force --sign - --entitlements build/permissoes.plist "$app"

exportar() {
cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$1</string>
  <key>teamID</key><string>${APPLE_TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><true/>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath build/DeixaComigo.xcarchive \
  -exportOptionsPlist build/ExportOptions.plist -exportPath "$2" "${auth[@]}"
}

# Primeiro exporta aqui e confere o pacote assinado: sem as permissões de aviso, não manda à Apple.
exportar export build/conferir
rm -rf build/conferir/Payload && (cd build/conferir && unzip -q ./*.ipa)
python3 scripts/conferir-assinado.py build/conferir/Payload/DeixaComigo.app
exportar upload build/envio
echo "Versão ${numero} enviada ao TestFlight (só testadores internos)."
