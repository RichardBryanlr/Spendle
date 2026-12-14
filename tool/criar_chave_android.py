"""Cria a chave de assinatura do APK do Spendle e guarda no GitHub.

Uso (uma vez só):  python tool/criar_chave_android.py

- Gera uma chave RSA e um arquivo PKCS#12 com senha aleatória.
- Envia arquivo, senha e alias como segredos do repositório com o `gh`
  (ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS).
- Salva uma cópia de segurança FORA do projeto, em
  Documentos/Spendle-chave-android. Guarde essa pasta: sem a mesma chave,
  os celulares não aceitam instalar as próximas versões por cima.

A senha nunca é impressa na tela.
"""

import base64
import datetime
import secrets
import subprocess
import sys
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

ALIAS = "spendle"
BACKUP_DIR = Path.home() / "Documents" / "Spendle-chave-android"


def gh_secret(name: str, value: str) -> None:
    subprocess.run(["gh", "secret", "set", name], input=value.encode(), check=True)


def main() -> None:
    p12_path = BACKUP_DIR / "spendle-upload.p12"
    if p12_path.exists():
        sys.exit(f"Já existe uma chave em {p12_path}. Não criei outra para não perder a atual.")

    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([
        x509.NameAttribute(NameOID.COMMON_NAME, "Spendle"),
        x509.NameAttribute(NameOID.COUNTRY_NAME, "BR"),
    ])
    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=365 * 30))
        .sign(key, hashes.SHA256())
    )
    password = secrets.token_urlsafe(24)
    p12 = pkcs12.serialize_key_and_certificates(
        ALIAS.encode(),
        key,
        cert,
        None,
        serialization.BestAvailableEncryption(password.encode()),
    )

    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    p12_path.write_bytes(p12)
    (BACKUP_DIR / "LEIA-ME.txt").write_text(
        "Chave de assinatura do APK do Spendle. NÃO apague e NÃO publique.\n"
        f"Arquivo: {p12_path.name}\nAlias: {ALIAS}\nSenha: {password}\n",
        encoding="utf-8",
    )

    gh_secret("ANDROID_KEYSTORE_BASE64", base64.b64encode(p12).decode())
    gh_secret("ANDROID_KEYSTORE_PASSWORD", password)
    gh_secret("ANDROID_KEY_ALIAS", ALIAS)
    print(f"Chave criada, enviada ao GitHub e copiada para {BACKUP_DIR}")


if __name__ == "__main__":
    main()
