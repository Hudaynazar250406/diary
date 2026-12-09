#!/usr/bin/env python3
"""Просмотр/перешифровка ansible-vault без Ansible (fallback для Windows).

Ansible не работает контроллером на Windows (нет fcntl/fork), а WSL на стенде
может быть недоступен. Этот скрипт читает тот же формат ($ANSIBLE_VAULT;1.1;
AES256), что и `ansible-vault`, и не заменяет его: на Linux пользуйтесь
`ansible-vault view`.

Формат: hexlify(salt_hex + b"\\n" + hmac_hex + b"\\n" + ciphertext_hex).
Ключи: PBKDF2-HMAC-SHA256, 10000 итераций, 80 байт (32 + 32 + 16).
Шифр: AES-256-CTR, открытый текст дополнен PKCS7.

Зависимость: pip install cryptography

    python scripts/vault_view.py ansible/group_vars/secrets.yml \\
        --vault-password-file ansible/.vault_pass

    # перешифровать тем же паролем (после ручной правки открытого текста)
    python scripts/vault_view.py ansible/group_vars/secrets.yml \\
        --vault-password-file ansible/.vault_pass --reencrypt
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import os
import sys

try:
    from cryptography.hazmat.primitives import padding
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
except ImportError:  # pragma: no cover
    sys.exit("Нужен пакет cryptography: python -m pip install cryptography")

HEADER = "$ANSIBLE_VAULT;1.1;AES256"


def _keys(password: str, salt: bytes) -> tuple[bytes, bytes, bytes]:
    dk = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 10000, 80)
    return dk[:32], dk[32:64], dk[64:80]


def decrypt(text: str, password: str) -> str:
    lines = text.strip().splitlines()
    if not lines or not lines[0].startswith("$ANSIBLE_VAULT"):
        raise SystemExit("Это не vault-файл: нет заголовка $ANSIBLE_VAULT")
    body = bytes.fromhex("".join(lines[1:]))
    salt_hex, hmac_hex, ct_hex = body.split(b"\n", 2)
    salt = bytes.fromhex(salt_hex.decode())
    signature = bytes.fromhex(hmac_hex.decode())
    ciphertext = bytes.fromhex(ct_hex.decode())

    key, hmac_key, iv = _keys(password, salt)
    expected = hmac.new(hmac_key, ciphertext, hashlib.sha256).digest()
    if not hmac.compare_digest(expected, signature):
        raise SystemExit("HMAC не совпал: неверный пароль Vault")

    decryptor = Cipher(algorithms.AES(key), modes.CTR(iv)).decryptor()
    padded = decryptor.update(ciphertext) + decryptor.finalize()
    unpadder = padding.PKCS7(128).unpadder()
    return (unpadder.update(padded) + unpadder.finalize()).decode()


def encrypt(text: str, password: str) -> str:
    salt = os.urandom(32)
    key, hmac_key, iv = _keys(password, salt)
    padder = padding.PKCS7(128).padder()
    padded = padder.update(text.encode()) + padder.finalize()
    encryptor = Cipher(algorithms.AES(key), modes.CTR(iv)).encryptor()
    ciphertext = encryptor.update(padded) + encryptor.finalize()
    signature = hmac.new(hmac_key, ciphertext, hashlib.sha256).digest()
    payload = (
        salt.hex().encode()
        + b"\n"
        + signature.hex().encode()
        + b"\n"
        + ciphertext.hex().encode()
    )
    body = payload.hex()
    wrapped = "\n".join(body[i : i + 80] for i in range(0, len(body), 80))
    return f"{HEADER}\n{wrapped}\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Просмотр ansible-vault без Ansible")
    parser.add_argument("path", help="зашифрованный файл")
    parser.add_argument(
        "--vault-password-file",
        required=True,
        help="файл с паролем Vault (например, ansible/.vault_pass)",
    )
    parser.add_argument(
        "--reencrypt",
        action="store_true",
        help="перешифровать файл тем же паролем (после правки открытого текста)",
    )
    args = parser.parse_args()

    password = open(args.vault_password_file, encoding="utf-8").read().strip()
    source = open(args.path, encoding="utf-8").read()

    if args.reencrypt:
        with open(args.path, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(encrypt(decrypt(source, password), password))
        print(f"перешифрован: {args.path}")
        return 0

    sys.stdout.write(decrypt(source, password))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
