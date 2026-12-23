"""Confere o pacote já assinado para a Apple: as duas extensões de aviso e as permissões (DC 4632)."""
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1])
for ext in ('Avisos.appex', 'Cartao.appex', 'Compartilhar.appex', 'Widgets.appex'):
    if not (app / 'PlugIns' / ext).is_dir():
        sys.exit(f'Falta a extensão {ext} no pacote assinado.')
saida = subprocess.run(['codesign', '-d', '--entitlements', ':-', str(app)], capture_output=True, check=True).stdout
permissoes = plistlib.loads(saida) if saida.strip() else {}
if permissoes.get('aps-environment') != 'production':
    sys.exit('O pacote assinado não tem a permissão de avisos da Apple (aps-environment de produção).')
if permissoes.get('com.apple.developer.usernotifications.communication') is not True:
    sys.exit('O pacote assinado não tem a permissão de avisos com a foto da pessoa (Communication Notifications).')
# Cartão (responder pelo aviso, DC 5101), Compartilhar e Widgets usam o login do painel guardado pelo app (DC 4637).
for alvo in (app, app / 'PlugIns' / 'Cartao.appex', app / 'PlugIns' / 'Compartilhar.appex', app / 'PlugIns' / 'Widgets.appex'):
    saida = subprocess.run(['codesign', '-d', '--entitlements', ':-', str(alvo)], capture_output=True, check=True).stdout
    grupos = (plistlib.loads(saida) if saida.strip() else {}).get('keychain-access-groups') or []
    if not any(str(g).endswith('.br.deixacomigo.app') for g in grupos):
        sys.exit(f'{alvo.name} saiu sem o grupo do Keychain: responder pelo aviso, Compartilhar e widgets não achariam o login.')
print('Pacote assinado com as extensões e as permissões de aviso.')
