# Decisões (ADR)

Formato curto: contexto, decisão, consequências. Status: **Proposta** até o usuário aprovar;
**Aceita** depois; **Substituída** quando outra decisão tomar o lugar.

## ADR-001: Motor próprio em Go dentro do repositório
- Status: Proposta (16/12/2026)
- Contexto: o WAHA roda fora do repositório e da stack, não faz ligação com áudio e o mantenedor recusa VoIP.
  A missão pede um repositório, um painel, uma stack.
- Decisão: criar `services/whatsapp-engine/` em Go, imagem própria no mesmo CI, serviço interno na stack do Chatwoot.
- Consequências: o time passa a manter um serviço Go; ganha controle de versão, segurança e ligações.

## ADR-002: whatsmeow oficial como biblioteca de mensagens
- Status: Proposta
- Contexto: whatsmeow (MPL-2.0) é a base do GOWS (motor atual do WAHA), do AstraCalls e do wuzapi; cobre tudo que o fork usa e mais.
- Decisão: usar `go.mau.fi/whatsmeow` oficial, commit fixado; nada de forks de terceiros (hypermeow, devlikeapro/whatsmeow).
- Consequências: atualizações por PR com testes; sem versões semânticas, só commits.

## ADR-003: Ligações com módulo derivado do meowcaller, sujeito à PoC
- Status: Proposta, depende da fase 3
- Contexto: whatsmeow não tem ligação. meowcaller (MIT, Go puro) tem a pilha completa, mas usa o fork hypermeow,
  mexe em campo privado e tem falhas conhecidas na ligação recebida. AstraCalls tem a pilha, mas é AGPL.
- Decisão: cópia interna do meowcaller em `third_party/` com imports trocados para o whatsmeow oficial,
  correção do PR #74 aplicada e, se possível, sem `reflect/unsafe`. AstraCalls só como leitura.
- Consequências: passamos a manter o módulo de ligações; ganhamos independência do fork de empresa.
- Plano B: whatsapp-rust (ROADMAP.md §3).

## ADR-004: Sessão única por número
- Status: Proposta
- Contexto: a missão pede, se possível, uma sessão para mensagens e ligações. Provado no código de dois projetos.
- Decisão: um cliente whatsmeow por número, compartilhado pelos módulos `messages` e `calls`; login como cliente web.
- Consequências: menos aparelhos ligados por número; uma queda derruba mensagens e ligações juntas (mitigado por reconexão automática).

## ADR-005: Camada de provedores com capacidades
- Status: Proposta
- Contexto: hoje a interface decide por `provider === 'waha'` em vários arquivos.
- Decisão: `capabilities` declaradas por provedor e expostas na caixa; o frontend decide por capacidade.
- Consequências: Cloud API, 360dialog, WAHA e nativo convivem; novos provedores entram sem espalhar `if`.

## ADR-006: Reaproveitar o fluxo de ligações da Cloud API
- Status: Proposta
- Contexto: o fork já tem `WhatsappVoiceCall`, controller, Notifier, RingTimeoutJob e widget WebRTC (PR #60).
- Decisão: o motor imita o contrato SDP da Meta; adicionar coluna `provider` e um adaptador por provedor; `iceServers` vindos do backend.
- Consequências: pouco código novo no frontend; ligações oficiais continuam iguais.

## ADR-007: Comunicação Rails ↔ motor
- Status: Proposta
- Decisão: Rails → motor por HTTP/JSON na rede interna com token de serviço; motor → Rails por webhook assinado (HMAC + timestamp) com outbox e reenvio; `event_id` para deduplicar.
- Alternativa descartada por ora: Redis Streams (acopla o motor ao Redis do Chatwoot); gRPC (mais ferramentas sem ganho claro neste volume).

## ADR-008: Dados do motor em banco separado
- Status: Proposta
- Decisão: banco `whatsapp_engine` no mesmo Postgres, usuário próprio com acesso só a ele. O Chatwoot não lê as chaves Signal.
- Consequências: backup junto do Chatwoot; isolamento de credenciais.

## ADR-009: Migração na mesma caixa, WAHA preservado
- Status: Proposta
- Contexto: `index_channel_whatsapp_on_phone_number` é único; `validate_provider_switch` proíbe trocar de/para `waha`.
- Decisão: permitir só a troca WAHA ↔ nativo na mesma caixa, com o mesmo número; WAHA fica até todas as caixas migrarem.
- Consequências: histórico preservado; volta em minutos.

## ADR-010: Sem código AGPL, sem `enterprise/`, sem binários prontos
- Status: Proposta
- Decisão: nada do AstraCalls nem de `enterprise/` do Chatwoot; nenhum `.so`, `.dll` ou `.wasm` de terceiros; tudo compilado do código-fonte.
- Consequências: mais trabalho próprio; sem risco de licença além do codec MLow (revisão jurídica).
