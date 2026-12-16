#!/bin/sh
# Cópia do banco antes de cada versão nova (deploy automático do Chatwoot CE, JMAG Labs).
#
# O App chama este script antes de `rails db:chatwoot_prepare` (que roda as migrações).
# - Faz uma cópia por versão: se a cópia desta versão já existe (reinício do mesmo
#   container), não repete.
# - Se a cópia falhar, o script para com erro: o App não sobe, nenhuma migração roda e o
#   Swarm volta sozinho para a versão anterior.
# - Não apaga cópias antigas. Para guardar só as últimas N cópias automáticas, defina
#   RELEASE_BACKUP_KEEP=N na stack (só depois de o usuário autorizar).
#
# Variáveis: POSTGRES_HOST, POSTGRES_PORT, POSTGRES_USERNAME, POSTGRES_PASSWORD e
# POSTGRES_DATABASE (as mesmas do App). Pasta: RELEASE_BACKUP_DIR (padrão abaixo).
set -eu
set +x

BACKUP_DIR="${RELEASE_BACKUP_DIR:-/app/storage/.release-backups}"
KEEP="${RELEASE_BACKUP_KEEP:-0}"
REVISION="$(cat /app/.git_sha 2>/dev/null || echo desconhecida)"
MARKER="$BACKUP_DIR/.ultima-versao-copiada"

log() { echo "[copia-do-banco] $*"; }

export PGHOST="${POSTGRES_HOST:?POSTGRES_HOST vazio}"
export PGPORT="${POSTGRES_PORT:-5432}"
export PGUSER="${POSTGRES_USERNAME:?POSTGRES_USERNAME vazio}"
export PGPASSWORD="${POSTGRES_PASSWORD:-}"
export PGDATABASE="${POSTGRES_DATABASE:?POSTGRES_DATABASE vazio}"

umask 077
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

if [ -f "$MARKER" ] && [ "$(cat "$MARKER")" = "$REVISION" ]; then
  log "Já existe cópia antes desta versão ($REVISION). Nada a fazer."
  exit 0
fi

if ! check_error="$(psql -X -q -t -A -c 'select 1' 2>&1 >/dev/null)"; then
  case "$check_error" in
    *"does not exist"*)
      log "O banco $PGDATABASE ainda não existe (instalação nova). Cópia dispensada."
      exit 0
      ;;
    *)
      log "Não consegui conectar ao banco para fazer a cópia. Parando antes das migrações." >&2
      exit 1
      ;;
  esac
fi

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
short="$(echo "$REVISION" | cut -c1-12)"
file="$BACKUP_DIR/auto-$stamp-$short.dump"
tmp="$file.parcial"
trap 'rm -f -- "$tmp"' EXIT

log "Copiando o banco antes da versão $short..."
pg_dump --format=custom --file="$tmp"
pg_restore --list "$tmp" >/dev/null
pg_restore --file=/dev/null "$tmp"
mv -- "$tmp" "$file"
chmod 600 "$file"
echo "$REVISION" > "$MARKER"
chmod 600 "$MARKER"
log "Cópia pronta e conferida: $file ($(wc -c < "$file" | tr -d ' ') bytes)."

case "$KEEP" in
  '' | *[!0-9]* | 0) ;;
  *)
    ls -1t "$BACKUP_DIR"/auto-*.dump 2>/dev/null | tail -n "+$((KEEP + 1))" | while read -r old; do
      rm -f -- "$old"
      log "Cópia automática antiga removida: $old"
    done
    ;;
esac
