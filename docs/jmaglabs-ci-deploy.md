# CI, imagem e deploy automático (fork JMAG Labs, edição CE)

Regra do projeto: o servidor é só produção. Teste roda no GitHub Actions; o código só chega
à produção como deploy da `main`.

## Fluxo

1. Branch `feature/…` ou `fix/…` criada da `develop`.
2. PR para a `develop`: o workflow **CI** (`.github/workflows/ci.yml`) roda lint e testes só
   do que mudou. Cada job tem no máximo 15 min. O QA aprova no PR.
3. PR da `develop` para a `main`: o CI roda de novo; o Master revisa e faz o merge.
4. Push na `main`: o workflow **Publish Chatwoot CE docker images**
   (`.github/workflows/publish_foss_docker.yml`) gera a imagem amd64, publica
   `jmaglabs/chatwoot:main-ce` e `jmaglabs/chatwoot:sha-<12>-ce` no Docker Hub (repositório privado) e troca a produção.

O build tem limite de 90 min: sem cache, a primeira geração (gems nativas no `bundle install`)
passa de 40 min no runner padrão. A geração de conferência já grava o cache do GitHub Actions,
então as próximas só refazem as camadas que mudaram.

O build só publica na `main` do repositório privado. A imagem leva o código da aplicação:
antes de enviar, o workflow pergunta à API do Docker Hub se `jmaglabs/chatwoot` é privado
(`.github/ci/check_private_image.sh`). Se faltar secret, a consulta falhar ou o repositório
estiver público, interrompe a publicação sem enviar nada.

## O que o CI testa

| Parte | O que roda |
|---|---|
| Backend | banco de teste do zero (`db:schema:load`), schema com todas as migrações, `zeitwerk:check`, Rubocop nos `.rb` alterados e RSpec dos specs ligados aos arquivos alterados |
| Frontend | ESLint nos `.js`/`.vue` alterados e Vitest dos specs vizinhos dos arquivos alterados |

Ao alterar o schema ou a migração dos lembretes, o RSpec verifica as quatro chaves no
banco criado pelo schema e após reaplicar a migração em uma transação de teste.

A escolha dos specs está em `.github/ci/changed_specs.rb`. Um push na `develop` que muda
dependências (ou um disparo manual) só aquece o cache, para os PRs ficarem rápidos.

Os workflows que vieram do Chatwoot oficial (suíte completa em 16 máquinas, build arm64,
publicação EE, robôs de issue etc.) ficam **desligados** no GitHub (Actions > workflow >
Disable workflow): gastariam a cota de 2.000 min/mês ou dependem de segredos do Chatwoot.
Só `CI` e `Publish Chatwoot CE docker images` ficam ligados. Ao trazer código novo do
upstream, conferir se apareceu workflow novo e desligá-lo.

## Deploy automático

O job "Pôr no ar" chama o webhook de serviço do Portainer com `?tag=sha-<12>-ce`:

1. troca o App e espera `/app/login` mostrar o commit novo (`GIT_SHA`) e `/api` responder
   banco e Redis `ok` (até 15 min);
2. depois troca o Sidekiq (ele só sobe quando não há migração pendente).

Sem os secrets `PORTAINER_WEBHOOK_APP` e `PORTAINER_WEBHOOK_SIDEKIQ` ou sem a variável
`PRODUCTION_URL` (endereço do site, com `https://`), a imagem é publicada e a produção não é
trocada (aviso no Actions). Para mudar o domínio, basta trocar a variável.

### Cópia do banco

Antes das migrações, o App roda `docker/entrypoints/ce_release_backup.sh`:

- uma cópia por versão nova, em `/app/storage/.release-backups/auto-<data>-<commit>.dump`
  (pasta 700, arquivo 600), conferida com `pg_restore`;
- se a cópia falhar, o App não sobe e nenhuma migração roda;
- não apaga cópias antigas. `RELEASE_BACKUP_KEEP=N` guarda só as últimas N automáticas
  (usar só com autorização do usuário).

### Voltar versão

- Automático: com healthcheck em `/health` e `update_config.failure_action: rollback`, o
  Swarm volta para a versão anterior se a nova não ficar saudável.
- Na primeira troca de stack, guardar as duas definições anteriores e os respectivos
  digests; para voltar, restaurar essas definições pela API do Portainer e conferir os
  dois serviços.
- Para versões já publicadas com `sha-<12>-ce`, usar Actions > Publish Chatwoot CE docker images > Run workflow na `main` com
  `deploy_tag = sha-<12 do commit anterior>-ce`. O resumo de cada deploy mostra a tag de volta.
- Banco: restaurar a cópia `auto-…dump` com `pg_restore` (só com autorização do usuário).

### Configuração da stack (Portainer, uma vez)

Mudanças feitas só pela API (`PUT /api/stacks/{id}`), com diff linha a linha conferido.
Valores de ambiente não mudam. Ordem:

1. Primeiro build da `main` com este workflow (publica `main-ce`; ainda sem deploy).
2. Repositório `jmaglabs/chatwoot` privado no Docker Hub e registro do Docker Hub com
   credencial no Portainer (Registries). Confirmar que o servidor baixa a imagem antes de
   alterar as stacks.
3. Cópia manual do banco; PUT da stack do App; conferir versão, `/api` e login; depois o
   PUT da stack do Sidekiq.
4. Só então criar os webhooks dos dois serviços e os secrets `PORTAINER_WEBHOOK_*`. Antes da
   mudança da stack o App não faz a cópia automática, então o deploy não pode ligar.

App (`chatwoot-ce-app`):

```yaml
    image: jmaglabs/chatwoot:main-ce
    # no fim do command, antes de db:chatwoot_prepare:
    #   if [ -x /app/docker/entrypoints/ce_release_backup.sh ]; then
    #     /app/docker/entrypoints/ce_release_backup.sh
    #   fi
    healthcheck:
      test: ['CMD-SHELL', "wget -q -O /dev/null --header 'X-Forwarded-Proto: https' http://127.0.0.1:3000/health || exit 1"]
      interval: 15s
      timeout: 5s
      retries: 5
      start_period: 600s
    deploy:
      update_config:
        order: stop-first
        parallelism: 1
        failure_action: rollback
        monitor: 60s
      rollback_config:
        order: stop-first
        parallelism: 1
```

Sidekiq (`chatwoot-ce-sidekiq`): `image: jmaglabs/chatwoot:main-ce` e o mesmo
`update_config`/`rollback_config`.

O webhook troca só a imagem do serviço; o arquivo da stack continua com `main-ce`. Depois de
voltar versão pelo `deploy_tag`, não usar "Update the stack" no Portainer até a `main` ter a
correção: isso puxaria de novo a `main-ce` mais recente.

O cabeçalho `X-Forwarded-Proto: https` evita o redirecionamento do `FORCE_SSL` no healthcheck.

## Secrets e variáveis do repositório

| Nome | Tipo | Uso |
|---|---|---|
| `DOCKERHUB_USERNAME` / `DOCKERHUB_TOKEN` | secret | conferir o repositório privado e publicar a imagem |
| `PORTAINER_WEBHOOK_APP` | secret | URL do webhook do serviço App |
| `PORTAINER_WEBHOOK_SIDEKIQ` | secret | URL do webhook do serviço Sidekiq |
| `PRODUCTION_URL` | variável | endereço do site para conferir a versão |

Nenhum segredo fica no código, no log ou no Trello.
