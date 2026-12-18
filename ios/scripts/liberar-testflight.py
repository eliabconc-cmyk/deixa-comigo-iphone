"""Libera uma compilação já enviada para o grupo INTERNO do TestFlight.

Usa a chave do App Store Connect (variáveis ASC_*). O registro da execução é público:
não imprime e-mail, nome de testador nem identificadores da conta, só estados e contagens.
Nunca envia para revisão da App Store nem para grupo externo.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # PyJWT[crypto]

API = 'https://api.appstoreconnect.apple.com/v1'
BUNDLE = 'br.deixacomigo.app'


def token():
    agora = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': agora, 'exp': agora + 900,
                       'aud': 'appstoreconnect-v1'}, os.environ['ASC_KEY_P8'], algorithm='ES256',
                      headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def chamar(metodo, caminho, corpo=None, consulta=None, repetir_404=0):
    url = API + caminho + ('?' + urllib.parse.urlencode(consulta) if consulta else '')
    dados = json.dumps(corpo).encode() if corpo is not None else None
    req = urllib.request.Request(url, data=dados, method=metodo,
                                 headers={'Authorization': 'Bearer ' + token(),
                                          'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            texto = r.read()
            return json.loads(texto) if texto else {}
    except urllib.error.HTTPError as e:
        if e.code == 404 and repetir_404 > 0:
            # Logo depois de VALID a Apple ainda pode não achar a compilação (DC 4632).
            time.sleep(30)
            return chamar(metodo, caminho, corpo, consulta, repetir_404 - 1)
        erros = json.loads(e.read() or b'{}').get('errors', [])
        sys.exit(f'Apple recusou {metodo} {caminho.split("/")[1]}: {e.code} '
                 + '; '.join(x.get('code', '') + ' ' + x.get('detail', '') for x in erros))


def grupo_interno(grupos):
    internos = [g for g in grupos if g['attributes'].get('isInternalGroup')]
    if len(internos) != 1:
        sys.exit(f'Esperava 1 grupo interno, achei {len(internos)}: confira no App Store Connect.')
    return internos[0]


def reenviar_convite():
    """Pede à Apple um novo e-mail de convite para cada testador do grupo interno."""
    apps = chamar('GET', '/apps', consulta={'filter[bundleId]': BUNDLE})['data']
    if len(apps) != 1:
        sys.exit('App não encontrado pelo identificador.')
    grupo = grupo_interno(chamar('GET', f'/apps/{apps[0]["id"]}/betaGroups', consulta={'limit': 50})['data'])
    testadores = chamar('GET', f'/betaGroups/{grupo["id"]}/betaTesters', consulta={'limit': 50})['data']
    for t in testadores:
        chamar('POST', '/betaTesterInvitations', {'data': {'type': 'betaTesterInvitations', 'relationships': {
            'app': {'data': {'type': 'apps', 'id': apps[0]['id']}},
            'betaTester': {'data': {'type': 'betaTesters', 'id': t['id']}}}}})
    print(f'Convite reenviado a {len(testadores)} testador(es) do grupo interno.')


def main(versao, espera_min=40):
    apps = chamar('GET', '/apps', consulta={'filter[bundleId]': BUNDLE})['data']
    if len(apps) != 1:
        sys.exit('App não encontrado pelo identificador.')
    app = apps[0]['id']
    fim = time.time() + espera_min * 60
    while True:
        builds = chamar('GET', '/builds', consulta={'filter[app]': app, 'filter[version]': versao,
                                                     'limit': 5})['data']
        estado = builds[0]['attributes']['processingState'] if builds else 'AINDA_NAO_APARECEU'
        print(f'Compilação {versao}: {estado}', flush=True)
        if estado == 'VALID':
            break
        if estado in ('FAILED', 'INVALID'):
            sys.exit('A Apple recusou a compilação no processamento.')
        if time.time() > fim:
            sys.exit('A Apple ainda está processando; rode esta etapa de novo mais tarde.')
        time.sleep(60)
    build = builds[0]['id']
    grupos = chamar('GET', f'/apps/{app}/betaGroups', consulta={'limit': 50})['data']
    grupo = grupo_interno(grupos)
    testadores = chamar('GET', f'/betaGroups/{grupo["id"]}/betaTesters', consulta={'limit': 50})['data']
    print(f'Grupo interno com {len(testadores)} testador(es).')
    chamar('POST', f'/betaGroups/{grupo["id"]}/relationships/builds',
           {'data': [{'type': 'builds', 'id': build}]}, repetir_404=20)
    detalhe = chamar('GET', f'/builds/{build}/buildBetaDetail')['data']['attributes']
    print('Teste interno:', detalhe.get('internalBuildState'))
    print('Teste externo:', detalhe.get('externalBuildState'), '(não usado)')


if __name__ == '__main__':
    if sys.argv[1] == 'reenviar-convite':
        reenviar_convite()
    else:
        main(sys.argv[1])
