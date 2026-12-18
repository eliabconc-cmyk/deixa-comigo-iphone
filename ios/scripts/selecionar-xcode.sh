# Carregado por ambos os passos do Mac. Não altera o Xcode global do computador.
# Prefere a versão estável 26 mais nova instalada pelo GitHub.
escolha=$(python3 - <<'PY'
import re
from pathlib import Path

versoes = []
for app in Path('/Applications').glob('Xcode_26*.app'):
    nome = re.fullmatch(r'Xcode_(26(?:\.\d+)*)\.app', app.name)
    diretorio = app / 'Contents/Developer'
    if nome and diretorio.is_dir():
        versoes.append((tuple(map(int, nome[1].split('.'))), diretorio))
if versoes:
    print(max(versoes)[1])
PY
)
if [[ -n "$escolha" ]]; then
  export DEVELOPER_DIR="$escolha"
fi
versao=$(xcodebuild -version | awk '/^Xcode / {print $2}')
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
if ! [[ ${versao%%.*} =~ ^[0-9]+$ && ${sdk%%.*} =~ ^[0-9]+$ ]] ||
   (( ${versao%%.*} < 26 || ${sdk%%.*} < 26 )); then
  echo "O TestFlight exige Xcode 26 e SDK do iOS 26 ou superiores. Mac com Xcode $versao e SDK $sdk." >&2
  exit 2
fi
echo "Xcode $versao, SDK do iOS $sdk"
