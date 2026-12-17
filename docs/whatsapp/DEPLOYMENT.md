# Implantação (proposta para as fases 5 em diante)

Nada aqui foi aplicado. Nenhuma mudança em produção nesta etapa.

## 1. Onde roda

Produção do Chatwoot: Docker Swarm, com uma stack para o App e outra para o Sidekiq. O motor entra como **mais um serviço da mesma rede interna**, sem domínio próprio.

| Serviço | Imagem | Réplicas | Rede | Portas públicas |
|---|---|---|---|---|
| chatwoot web | `jmaglabs/chatwoot` (atual) | atual | interna + proxy | as de hoje |
| chatwoot worker | `jmaglabs/chatwoot` (atual) | atual | interna | nenhuma |
| **whatsapp-engine** | `jmaglabs/chatwoot-whatsapp-engine:sha-<12>` (Docker Hub, como a do Chatwoot) | **1** (sessão não pode rodar em dois lugares) | interna | só áudio WebRTC: 1 porta UDP + mesma porta TCP (ex.: 3478x) |
| coturn (opcional) | `coturn/coturn` oficial | 1 | host | 3478 UDP/TCP, 5349 TLS, faixa de relay |

Sugestão: uma stack nova só para o motor, para publicá-lo sem mexer nas stacks do App e do Sidekiq.
A fila interna de publicação (uma por vez) vale também para ela.

## 2. Imagem e CI

- Mesmo repositório, workflow próprio `.github/workflows/whatsapp-engine.yml`: `go vet`, `staticcheck`,
  `go test -race`, `govulncheck`, build multi-stage (`golang` → `distroless/static`, sem cgo se a
  PoC confirmar Opus em Go puro).
- Tag pela SHA do commit, como a imagem do Chatwoot. Sem binários prontos de terceiros.
- Publicação só do commit da `main` aprovado pela Friday, como o resto do fork.

## 3. Configuração (variáveis, sem valores reais no Git)

| Variável | Onde | Uso |
|---|---|---|
| `WHATSAPP_NATIVE_ENABLED` | Super Admin (installation config) | Liga o provedor na instalação |
| `WHATSAPP_ENGINE_URL` | Super Admin | Ex.: `http://whatsapp-engine:8080` (rede interna) |
| `WHATSAPP_ENGINE_TOKEN` | Secret do Swarm nos dois lados | Token de serviço Rails → motor |
| `ENGINE_DATABASE_URL` | Secret do Swarm no motor | Banco `whatsapp_engine`, usuário próprio |
| `ENGINE_PUBLIC_IP`, `ENGINE_RTC_PORT` | Env do motor | IP público e porta única do WebRTC |
| `TURN_SECRET` | Secret do Swarm (motor + coturn) | Credenciais TURN temporárias |

## 4. Saúde, logs e alertas

- `/healthz` (processo vivo) e `/readyz` (banco ok + sessões carregadas) no healthcheck do Swarm.
- Métricas: sessões por estado, reconexões, eventos pendentes no outbox, ligações ativas, perda de
  pacotes e jitter por ligação, CPU por ligação.
- Alertas: sessão caída por mais de 5 min (e-mail que já existe para o WAHA), outbox acima de 100
  eventos, motor reiniciando.
- Logs em JSON, sem conteúdo de mensagem, sem chaves, números mascarados.

## 5. Persistência e backup

- Chaves das sessões no banco `whatsapp_engine` (mesmo servidor Postgres, banco e usuário separados).
  Entra no backup existente do Chatwoot; restaurar evita reparear todos os números.
- Sem volume de disco obrigatório (mídia em trânsito é temporária).
- Atualização do motor: parar (sessões caem por segundos), subir a nova imagem, reconexão automática.
  Ligações em andamento caem: publicar fora do horário de atendimento.

## 6. Volta (rollback)

- Motor: voltar a tag anterior no orquestrador (menos de 5 min).
- Caixa: trocar o provedor de volta para `waha` e parear (ROADMAP.md §4).
- Banco do motor: as migrações dele são só aditivas; backup antes de cada versão.

## 7. Janelas

- Respeitar a fila única de publicação e as janelas proibidas registradas na documentação interna.
