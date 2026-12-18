"""Confere o produto real do Xcode antes de empacotar ou enviar ao TestFlight."""
import plistlib
import re
import sys
from pathlib import Path

info = plistlib.loads((Path(sys.argv[1]) / 'Info.plist').read_bytes())
sdk = re.fullmatch(r'iphoneos(\d+)(?:\.\d+)*', info.get('DTSDKName', ''))
if not sdk or int(sdk[1]) < 26 or int(info.get('DTXcode', 0)) < 2600:
    sys.exit('A Apple exige Xcode 26 e SDK do iOS 26 ou superiores para o aparelho.')
if info.get('UIDeviceFamily') != [1] or info.get('CFBundleIdentifier') != 'br.deixacomigo.app':
    sys.exit('O pacote não corresponde ao Deixa Comigo exclusivo para iPhone.')
if len(sys.argv) > 2 and info.get('CFBundleVersion') != sys.argv[2]:
    sys.exit('A compilação não corresponde ao número desta execução.')
for ext in ('Avisos.appex', 'Cartao.appex', 'Compartilhar.appex', 'Widgets.appex'):
    if not (Path(sys.argv[1]) / 'PlugIns' / ext).is_dir():
        sys.exit(f'Falta a extensão {ext}: os avisos com foto e o cartão não iriam no app.')
