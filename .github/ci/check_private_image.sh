#!/usr/bin/env bash
# A imagem leva o código da aplicação: só publica se o Docker Hub confirmar o repositório privado.
set -euo pipefail
[[ "$DOCKER_REPO" == docker.io/jmaglabs/chatwoot ]]
if [[ -z "${DOCKERHUB_USERNAME:-}" || -z "${DOCKERHUB_TOKEN:-}" ]]; then
  echo "::error::Faltam os secrets DOCKERHUB_USERNAME e DOCKERHUB_TOKEN. Publicação interrompida."
  exit 1
fi

login=$(jq -n --arg u "$DOCKERHUB_USERNAME" --arg p "$DOCKERHUB_TOKEN" '{username: $u, password: $p}' |
  curl -fsS --max-time 20 -H 'Content-Type: application/json' --data @- https://hub.docker.com/v2/users/login) || {
  echo "::error::Não consegui entrar na API do Docker Hub. Publicação interrompida."
  exit 1
}
jwt=$(jq -r '.token // empty' <<<"$login")
echo "::add-mask::$jwt"

metadata=$(curl -fsS --max-time 20 -H "Authorization: Bearer $jwt" \
  https://hub.docker.com/v2/repositories/jmaglabs/chatwoot/) || {
  echo "::error::Não consegui ler o repositório jmaglabs/chatwoot no Docker Hub. Publicação interrompida."
  exit 1
}

if ! jq -e '.namespace == "jmaglabs" and .name == "chatwoot" and .is_private == true' <<<"$metadata" >/dev/null; then
  echo "::error::O Docker Hub não confirmou que jmaglabs/chatwoot é privado. Publicação interrompida."
  exit 1
fi
echo "Docker Hub confirmou jmaglabs/chatwoot privado."
