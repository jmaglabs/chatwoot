#!/usr/bin/env bash
# Só o marcador sem arquivos pode ser enviado antes da confirmação de privacidade.
set -euo pipefail
[[ "$DOCKER_REPO" == ghcr.io/jmaglabs/chatwoot-ce ]]
endpoint="https://api.github.com/users/jmaglabs/packages/container/chatwoot-ce"
metadata="$RUNNER_TEMP/chatwoot-package.json"

read_package() {
  curl -sS --max-time 20 -o "$metadata" -w '%{http_code}' \
    -H "Authorization: Bearer $GH_TOKEN" -H 'Accept: application/vnd.github+json' "$endpoint"
}

status=$(read_package)
if [[ "$status" == 404 ]]; then
  # Dockerfile via stdin, sem contexto de build e sem fontes do repositório.
  printf 'FROM scratch\nLABEL org.opencontainers.image.source="https://github.com/jmaglabs/chatwoot"\n' |
    docker buildx build --provenance=false --push -t "$DOCKER_REPO:registry-check" -
  for delay in 1 2 4 8; do
    sleep "$delay"
    status=$(read_package)
    [[ "$status" == 404 ]] || break
  done
fi

if [[ "$status" != 200 ]] || ! jq -e '
  .name == "chatwoot-ce" and .package_type == "container" and
  .owner.login == "jmaglabs" and .visibility == "private"
' "$metadata" >/dev/null; then
  echo "::error::O GitHub não confirmou que a imagem é privada. Publicação interrompida."
  exit 1
fi
