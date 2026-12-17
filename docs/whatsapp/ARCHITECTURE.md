# Arquitetura recomendada: WhatsApp nativo (mensagens + ligações)

Status: **proposta**, aguardando aprovação do usuário e o resultado da PoC (fase 3). Nenhum código
foi escrito.

## 1. Decisão em uma frase

Um serviço interno em Go, `whatsapp-engine`, no mesmo repositório do fork, construído sobre o
**whatsmeow oficial** (mensagens) com um **módulo de ligações derivado do meowcaller** (MIT) e
**pion/webrtc** para levar o áudio ao navegador do agente. Uma única sessão (um dispositivo ligado)
por número para mensagens e ligações. O Rails conversa com ele por uma **camada de provedores**
com capacidades declaradas; WAHA e Cloud API continuam funcionando.

## 2. Visão geral

```mermaid
flowchart LR
  subgraph Navegador do agente
    UI[Chatwoot Vue<br/>widget de ligação]
  end
  subgraph Stack Chatwoot (Swarm)
    WEB[chatwoot web<br/>Rails + ActionCable]
    WRK[chatwoot worker<br/>Sidekiq]
    ENG[whatsapp-engine<br/>Go: whatsmeow + calls + pion]
    PG[(Postgres<br/>chatwoot + whatsapp_engine)]
    RD[(Redis)]
    TURN[coturn<br/>opcional]
  end
  WA[(Servidores do WhatsApp<br/>e relays de mídia)]

  UI -- HTTPS / ActionCable --> WEB
  UI -- WebRTC áudio --> ENG
  UI -. se a rede bloquear UDP .-> TURN -.-> ENG
  WEB -- API interna + token --> ENG
  WRK -- API interna + token --> ENG
  ENG -- eventos assinados (HMAC) --> WEB
  WEB --> PG
  WRK --> PG
  WEB --> RD
  WRK --> RD
  ENG -- schema/banco próprio --> PG
  ENG -- WebSocket Noise (sessão) --> WA
  ENG -- SRTP via relay --> WA
```

Fluxo de mensagem recebida: WhatsApp → motor → evento assinado → `Webhooks::WhatsappNativeController`
→ job no Sidekiq → serviços `Whatsapp::Native::*` → contato, conversa e mensagem.

Fluxo de ligação recebida:

```mermaid
sequenceDiagram
  participant C as Cliente (WhatsApp)
  participant E as whatsapp-engine
  participant R as Rails
  participant A as Agente (navegador)
  C->>E: oferta de ligação (CallOffer)
  E->>E: cria par WebRTC (pion), gera oferta SDP
  E->>R: evento call.incoming {call_id, from, sdp_offer}
  R->>A: ActionCable "tocando" (Notifier atual)
  A->>R: pre_accept {sdp_answer}
  R->>E: POST /calls/:id/accept {sdp_answer}
  E->>C: aceita no WhatsApp (sinalização + relay)
  A-->>E: áudio Opus (WebRTC)
  E-->>C: áudio MLow (SRTP)
  E->>R: evento call.ended {motivo, duração}
```

É o **mesmo contrato** que o widget já usa com a Meta (recebida: provedor manda a oferta SDP,
navegador responde; feita: navegador manda a oferta, provedor devolve a resposta). O motor faz o
papel da Meta.

## 3. Camada de provedores

Hoje `Channel::Whatsapp#provider_service` escolhe a classe por `provider`, e a interface decide por
`provider === 'waha'`. Proposta:

- `Whatsapp::Providers::BaseService` passa a declarar `capabilities` (lista fixa por provedor).
- Novo provedor `whatsapp_native` (`Whatsapp::Providers::NativeService`).
- A caixa expõe `capabilities` no JSON; o frontend decide por capacidade, não por nome do provedor.

| Capacidade | Cloud API | 360dialog | WAHA | Nativo |
|---|---|---|---|---|
| `pairing_qr` | — | — | ✓ | ✓ |
| `pairing_code` | — | — | — | ✓ |
| `templates` | ✓ | ✓ | — | — |
| `free_window` (sem janela de 24 h) | — | — | ✓ | ✓ |
| `media` | ✓ | ✓ | ✓ | ✓ |
| `reactions` | — | — | — | ✓ |
| `edit_revoke_outbound` | — | — | — | ✓ |
| `read_receipts_outbound` | — | — | — | ✓ |
| `typing` | — | — | — | ✓ |
| `calls_inbound` | ✓ | — | — | ✓ (PoC) |
| `calls_outbound` | ✓ | — | — | ✓ (PoC) |

(Marcas ✓/— refletem o que o fork faz hoje ou fará no nativo; recursos que o WAHA tem mas o
fork não usa ficam como —.)

## 4. O motor (`whatsapp-engine`)

| Módulo | Responsabilidade | Base |
|---|---|---|
| `session` | Pareamento (QR e código), conexão, reconexão, estado, logout. Um cliente whatsmeow por número. | whatsmeow |
| `store` | Chaves Signal e dispositivos em Postgres (banco ou schema `whatsapp_engine`, usuário próprio). | whatsmeow `sqlstore` |
| `messages` | Envio e recebimento: texto, mídia, localização, contato, resposta, reação, edição, exclusão, recibos, digitando. | whatsmeow |
| `media` | Download e decriptação sob demanda; envio por stream (sem base64). | whatsmeow |
| `calls` | Sinalização e mídia de ligação (oferta, aceite, recusa, fim, relay, SRTP, codec MLow). | derivado do meowcaller (MIT), imports trocados para whatsmeow oficial |
| `bridge` | Par WebRTC com o navegador, conversão Opus 48 kHz ↔ MLow 16 kHz. | pion/webrtc + opus |
| `events` | Fila de saída (outbox) com reenvio e assinatura HMAC + timestamp. | próprio |
| `api` | API interna HTTP/JSON, autenticada por token de serviço, só na rede interna. | próprio |
| `ops` | `/healthz`, `/readyz`, métricas Prometheus, logs JSON com mascaramento. | próprio |

Regras do motor:
- Login sempre como cliente **web** (o Android quebra a mídia de ligação, issue #56 do meowcaller).
- Uma sessão por número; o motor recusa criar segunda sessão para o mesmo número.
- O motor não conhece contas do Chatwoot: recebe `session_id` opaco gerado pelo Rails.
- Nenhuma porta pública além do áudio WebRTC (UDP/TCP em porta única).

### API interna (rascunho)

| Método | Rota | Uso |
|---|---|---|
| POST | `/v1/sessions` | Criar sessão (id opaco, URL de eventos, segredo HMAC) |
| GET | `/v1/sessions/:id` | Estado (conectado, aguardando QR, desconectado) e QR atual |
| POST | `/v1/sessions/:id/pair-code` | Pedir código de pareamento para um telefone |
| POST | `/v1/sessions/:id/logout` | Desconectar e apagar chaves |
| POST | `/v1/sessions/:id/messages` | Enviar (texto, mídia por URL interna assinada, reação, edição, exclusão) |
| POST | `/v1/sessions/:id/read` | Marcar como lida |
| GET | `/v1/media/:token` | Baixar mídia recebida (token de uso único, prazo curto) |
| POST | `/v1/sessions/:id/calls` | Ligar (`sdp_offer` do navegador) |
| POST | `/v1/sessions/:id/calls/:call_id/accept` | Atender (`sdp_answer` do navegador) |
| POST | `/v1/sessions/:id/calls/:call_id/reject` | Recusar |
| POST | `/v1/sessions/:id/calls/:call_id/hangup` | Encerrar |
| GET | `/v1/ice-servers` | STUN/TURN com credencial temporária para o navegador |

Eventos (motor → Rails): `session.status`, `message.received`, `message.sent` (eco do celular),
`message.ack`, `message.edited`, `message.revoked`, `message.reaction`, `call.incoming`,
`call.answer` (resposta SDP na ligação feita), `call.accepted_elsewhere`, `call.ended`.
Todos com `event_id` único (deduplicação) e `X-Signature: t=<ts>,v1=<hmac-sha256>`.

## 5. Lado Rails

Pastas novas (baixo conflito com o upstream):
- `app/services/whatsapp/native/` (cliente da API do motor, tradutores de eventos, serviço de sessão)
- `app/services/whatsapp/providers/native_service.rb`
- `app/controllers/webhooks/whatsapp_native_controller.rb` + `app/jobs/webhooks/whatsapp_native_events_job.rb`
- `app/javascript/dashboard/routes/dashboard/settings/inbox/channels/native/`

Reaproveitado sem mudança de comportamento:
- `WhatsappVoiceCall`, `WhatsappVoiceCallsController` (a chamada à Meta vira chamada ao provedor),
  `VoiceCalls::Notifier`, `RingTimeoutJob`, `useWhatsappVoiceCall.js`, `WhatsappVoiceCallWidget.vue`.
- Mudanças pequenas: coluna aditiva `provider` em `whatsapp_voice_calls`; `iceServers` vindos do
  backend no widget (hoje `[]`); um adaptador de ligação por provedor (`Whatsapp::VoiceCalls::Providers::{Cloud,Native}`).

Ganchos no core (mínimos): `Channel::Whatsapp::PROVIDERS`, `provider_service`, regra de troca de
provedor (WAHA → nativo na mesma caixa), `message_window_service` (sem janela de 24 h), rotas,
locales en/pt_BR.

## 6. Dados

| Dado | Onde | Dono |
|---|---|---|
| Caixa, contato, conversa, mensagem, ligação | banco do Chatwoot | Rails |
| `session_id`, URL do motor, segredo HMAC da caixa | `channel_whatsapp.provider_config` (segredos em colunas criptografadas, ver SECURITY.md) | Rails |
| Chaves Signal, dispositivo, cache de contatos/lid | banco `whatsapp_engine` (usuário Postgres próprio) | Motor |
| Outbox de eventos | banco `whatsapp_engine` | Motor |
| Mídia recebida em trânsito | disco temporário do motor, apagada após o Rails baixar (TTL curto) | Motor |
| Gravação de ligação | desligada por padrão; se ligada, Active Storage do Chatwoot | Rails |

Migrações no Chatwoot: só aditivas. O banco do motor é migrado pelo próprio motor (whatsmeow `sqlstore` + tabelas próprias).

## 7. Estrutura do repositório

```
services/whatsapp-engine/        # motor em Go (go.mod próprio)
  cmd/engine/main.go
  internal/{session,store,messages,media,calls,bridge,events,api,ops}/
  third_party/meowcaller/        # cópia interna com imports trocados (MIT, com LICENSE)
  THIRD_PARTY_NOTICES.md
  Dockerfile
app/services/whatsapp/native/
app/services/whatsapp/providers/native_service.rb
app/controllers/webhooks/whatsapp_native_controller.rb
app/javascript/dashboard/.../channels/native/
docker/whatsapp-engine/           # exemplo de stack (sem segredos)
docs/whatsapp/
.github/workflows/whatsapp-engine.yml   # go test -race, lint, build da imagem
```

## 8. Alternativas consideradas

| Opção | Por que não é a primeira escolha |
|---|---|
| Manter WAHA e pôr ligação nele (fork de WAHA + gows-plus + meowcaller) | Duas bases de terceiros (TypeScript + Go) para manter para sempre; o mantenedor recusa VoIP; continua fora do nosso repositório. |
| AstraCalls como motor | AGPL, um fornecedor, falhas de segurança, codec em C com binários commitados. |
| whatsapp-rust como motor | Rust (fora da stack do time); daria uma sessão só se as mensagens também fossem para Rust. **Plano B** se o áudio do meowcaller falhar na PoC. |
| Segundo dispositivo só para ligações (WaCalls ao lado do WAHA) | Não é sessão única; duplica pareamento e consome vaga de aparelho. |
| Serviços pagos (wavoip, green-api) | Pagos e com terceiro controlando a sessão. |
