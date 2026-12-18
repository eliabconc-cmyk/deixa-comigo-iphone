#!/usr/bin/env python3
"""Empacota somente o build de aparelho, sem assinatura, para assinatura pessoal."""
import argparse
import hashlib
import plistlib
import struct
import zipfile
from pathlib import Path


def verificar_binario(data):
    # Um simulador arm64 também usa Mach-O: a plataforma do load command deve
    # ser iOS (2), nunca iOS Simulator (7). Este alvo produz um binário thin.
    if len(data) < 32:
        raise ValueError('Executável incompleto.')
    magic, cpu, _, tipo, ncmds, tamanho, _, _ = struct.unpack_from('<8I', data)
    if magic != 0xFEEDFACF or cpu != 0x0100000C or tipo != 2:
        raise ValueError('O executável precisa ser Mach-O arm64 de aplicativo.')
    if 32 + tamanho > len(data):
        raise ValueError('Cabeçalho Mach-O incompleto.')
    offset = 32
    plataforma = None
    for _ in range(ncmds):
        if offset + 8 > 32 + tamanho:
            raise ValueError('Load command incompleto.')
        comando, size = struct.unpack_from('<2I', data, offset)
        if size < 8 or offset + size > 32 + tamanho:
            raise ValueError('Load command inválido.')
        if comando == 0x32:  # LC_BUILD_VERSION
            if size < 24:
                raise ValueError('LC_BUILD_VERSION incompleto.')
            plataforma = struct.unpack_from('<I', data, offset + 8)[0]
        offset += size
    if plataforma != 2:
        raise ValueError('O binário não é de iPhone físico; simulador não é instalável.')


def empacotar(app, destino):
    if not app.is_dir() or app.suffix != '.app':
        raise ValueError('Informe o .app de Release-iphoneos.')
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    if info.get('CFBundleSupportedPlatforms') != ['iPhoneOS']:
        raise ValueError('Este pacote não é de aparelho iPhone.')
    if info.get('CFBundlePackageType') != 'APPL':
        raise ValueError('O pacote não é um aplicativo.')
    nome = info.get('CFBundleExecutable', '')
    if not nome or Path(nome).name != nome:
        raise ValueError('Nome de executável inválido.')
    verificar_binario((app / nome).read_bytes())
    arquivos = sorted(app.rglob('*'))
    for file in arquivos:
        if file.is_symlink():
            raise ValueError('Este pacote não admite links simbólicos.')
        if file.name in {'_CodeSignature', 'embedded.mobileprovision'} or file.suffix.lower() in {
            '.p12', '.p8', '.pem', '.key', '.mobileprovision', '.provisionprofile', '.log', '.db', '.sqlite'
        }:
            raise ValueError('Artefato de assinatura ou dado privado não pertence ao pacote sem assinatura.')
    destino.parent.mkdir(parents=True, exist_ok=True)
    # Modo exclusivo evita substituir silenciosamente um artefato anterior.
    with zipfile.ZipFile(destino, 'x', compression=zipfile.ZIP_DEFLATED) as pacote:
        for file in arquivos:
            if file.is_file():
                pacote.write(file, Path('Payload') / app.name / file.relative_to(app))
    with zipfile.ZipFile(destino) as pacote:
        if pacote.testzip() is not None:
            raise ValueError('Arquivo ZIP inválido.')
    digest = hashlib.sha256(destino.read_bytes()).hexdigest()
    destino.with_suffix('.sha256').write_text(f'{digest}  {destino.name}\n')
    print(f'IPA sem assinatura: {destino.name} ({destino.stat().st_size} bytes).')
    print('Precisa ser assinado pela própria conta Apple antes de instalar; não é link de instalação direta.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path)
    parser.add_argument('destino', type=Path)
    args = parser.parse_args()
    empacotar(args.app, args.destino)
