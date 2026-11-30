#!/usr/bin/env bash
# Generates local Docker secret files for a GranaPaCa instance without overwriting existing ones.
# Secrets stay outside .env and Git, under infra/secrets/.

set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECRETS_DIR="${SCRIPT_DIR}/secrets"
ACTIVE_TMP_FILE=""

cleanup() {
  if [[ -n "${ACTIVE_TMP_FILE:-}" ]]; then
    rm -f -- "$ACTIVE_TMP_FILE" 2>/dev/null || true
    ACTIVE_TMP_FILE=""
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

generate_hex_32() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32 | tr -d '\r\n'
  else
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n'
  fi
}

create_secret_if_missing() {
  local name="$1"
  local target="${SECRETS_DIR}/${name}"

  if [[ -s "$target" ]]; then
    echo "Mantido (já existe): infra/secrets/${name}"
    return 0
  fi

  if [[ -e "$target" || -L "$target" ]]; then
    echo "ERRO: infra/secrets/${name} já existe, mas está vazio (0 bytes) ou inválido. Remova-o manualmente antes de gerar novamente." >&2
    return 1
  fi

  ACTIVE_TMP_FILE="$(mktemp "${SECRETS_DIR}/.${name}.XXXXXX")"

  generate_hex_32 > "$ACTIVE_TMP_FILE"
  if [[ ! -s "$ACTIVE_TMP_FILE" ]]; then
    echo "ERRO: falha ao gerar conteúdo aleatório para infra/secrets/${name}." >&2
    return 1
  fi

  # infra/secrets/ is 700 (owner-only on the host); files are 444 (read-only) so the
  # non-root chiseled API container (UID 1654) can read bind-mounted Docker secrets.
  chmod 444 "$ACTIVE_TMP_FILE"
  if ! ln "$ACTIVE_TMP_FILE" "$target" 2>/dev/null; then
    echo "ERRO: não foi possível criar infra/secrets/${name} de forma atômica (arquivo criado concorrentemente?)." >&2
    return 1
  fi
  rm -f -- "$ACTIVE_TMP_FILE"
  ACTIVE_TMP_FILE=""

  echo "Gerado: infra/secrets/${name}"
}

mkdir -p "$SECRETS_DIR"
chmod 700 "$SECRETS_DIR"

create_secret_if_missing "postgres_password.txt"
create_secret_if_missing "master_key.txt"

echo "Pronto. Guarde uma cópia segura de infra/secrets/master_key.txt fora da máquina (veja infra/BACKUP.md)."
