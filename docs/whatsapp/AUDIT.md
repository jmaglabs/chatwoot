# Auditoria: WhatsApp no fork (WAHA e ligações da Cloud API)

Fase 1 da missão "WhatsApp e telefonia nativos". Base auditada: `develop` em `b51880c1`
(16/12/2026). Só leitura: nenhum código foi alterado nesta etapa.

## 1. Resumo

| Item | Situação |
|---|---|
| Provedor WAHA (QR Code) | Em uso (PRs #14, #26, #33, #35, #43, #52). WAHA Core com motor GOWS. |
| Ligações WhatsApp | Só pela **Cloud API oficial** (Meta Calling API): recebidas (PR #60) e feitas (branch `feature/whatsapp-ligacoes-saida`, já na `develop`). Nenhuma ligação pela WAHA. |
| Camada de provedores | Existe de forma simples: `Channel::Whatsapp#provider_service` escolhe a classe por `provider` (`default`, `whatsapp_cloud`, `waha`). Não há capacidades declaradas. |
| Edição Enterprise | Removida do fork (pasta `enterprise/` não existe). Todo o código abaixo é MIT, escrito no fork. |
| Testes | 19 arquivos de spec (RSpec e Vitest) cobrem WAHA; 8 cobrem ligações. CI do GitHub roda só os specs ligados aos arquivos alterados. |

## 2. Inventário do provedor WAHA

### Backend

| Arquivo | Papel |
|---|---|
| `app/services/whatsapp/waha/config.rb` | Lê `WAHA_ENABLED`, `WAHA_API_URL`, `WAHA_API_KEY` do Super Admin (`GlobalConfigService`). Um servidor WAHA para a instalação toda. |
| `app/services/whatsapp/waha/client.rb` | Cliente HTTP (HTTParty) da API REST do WAHA: sessões, QR, `me`, lid→telefone, `send*`, download de mídia. Sem seguir redirecionamento; download só de `/api/files/...` no host configurado. |
| `app/services/whatsapp/waha/session_service.rb` | Cria/atualiza a sessão com webhook próprio (eventos `message.any`, `message.ack`, `message.edited`, `message.revoked`, `session.status`), QR, reconectar, desconectar, apagar, status e e-mail de reconexão. |
| `app/models/concerns/whatsapp_waha_session.rb` | Gera nome da sessão (`cw_<account>_<hex>`), `webhook_token` e `hmac_key` no servidor; protege essas chaves contra escrita pela API; proíbe trocar de/para `waha`. |
| `app/controllers/webhooks/waha_controller.rb` | `POST /webhooks/waha/:webhook_token`: acha a caixa pelo token (>= 32 caracteres), confere HMAC-SHA512 (`X-Webhook-Hmac`) em tempo constante, descarta sessão diferente e enfileira. |
| `app/jobs/webhooks/waha_events_job.rb` | Fila `low`; trava por conversa (Redis) para álbuns; reprocessa sem trava se esgotar. |
| `app/services/whatsapp/waha/incoming_event_service.rb` | Distribui eventos: mensagens, edição/exclusão, recibos (ack → enviado/entregue/lido/falhou) e status da sessão. |
| `app/services/whatsapp/waha/incoming_message_service.rb` | Cria contato/conversa/mensagem: texto, mídia (download até 100 MB), localização, vCards, resposta citada, anúncio (referral) e mensagens digitadas no celular (`external_echo`). Deduplicação por `source_id` + trava `Whatsapp::MessageDedupLock`. |
| `app/services/whatsapp/waha/message_update_service.rb` | Aplica edição e exclusão (só do autor, 30 dias). |
| `app/services/whatsapp/waha/contact_resolver.rb`, `chat_id.rb` | Conversão de ids (`@c.us`, `@s.whatsapp.net`, `@lid`), resolução lid→telefone pela API do WAHA, candidatos de número (9º dígito). |
| `app/services/whatsapp/waha/ad_referral.rb` | Lê o anúncio Click-to-WhatsApp do payload (GOWS). |
| `app/services/whatsapp/providers/waha_service.rb` | Envio: texto, imagem, arquivo, voz (`convert: true`), vídeo, resposta citada; lista numerada no lugar de botões; modelos (templates) recusados com aviso. |
| `app/controllers/api/v1/accounts/whatsapp/waha_sessions_controller.rb` | `GET session`, `POST reconnect`, `POST disconnect` por caixa; exige `authorize @inbox, :update?` (administrador). |
| `app/jobs/whatsapp/waha/webhook_sync_job.rb` | Atualiza o webhook de sessões antigas (eventos novos ou domínio novo). |
| `app/controllers/super_admin/whatsapp_providers_controller.rb`, `app/helpers/super_admin/whatsapp_providers_helper.rb`, `app_configs_controller.rb#test_waha` | Página Super Admin › WhatsApp (cartões Meta, WAHA, Evolution/Z-API/Uazapi "Em breve") e "Testar conexão". |
| `config/installation_config.yml` | Chaves `WAHA_*` (a chave é `type: secret`, mascarada na tela). |

Pontos tocados em arquivos originais do Chatwoot (risco de conflito com o upstream):
`app/models/channel/whatsapp.rb` (lista `PROVIDERS`, `provider_service`, `teardown_webhooks`),
`app/models/contact_inbox.rb` (aceita source id `@lid`), `app/services/conversations/message_window_service.rb`
(sem janela de 24 h para WAHA), `app/jobs/webhooks/whatsapp_events_job.rb`, `app/controllers/webhooks/whatsapp_controller.rb`,
`app/views/api/v1/models/_inbox.json.jbuilder` (esconde `webhook_token`/`hmac_key`), `app/views/layouts/vueapp.html.erb`
(`wahaEnabled`), `config/routes.rb`, `config/locales/{en,pt_BR}.yml`, `inboxMixin.js`, `useInbox.js`, `ReplyBox.vue`,
`Settings.vue`, `ConfigurationPage.vue`, `channels/Whatsapp.vue`.

### Frontend

| Arquivo | Papel |
|---|---|
| `settings/inbox/channels/Whatsapp.vue` | Escolha do provedor: Oficial, Twilio, Não oficial (WAHA ativo só se configurado). |
| `settings/inbox/channels/waha/WahaWhatsapp.vue` | Criação da caixa WAHA. |
| `settings/inbox/channels/waha/WahaConnection.vue` | QR com contagem, troca automática (até 10 vezes), status, reconectar e desconectar (consulta a cada 3 s). |
| `settings/inbox/channels/waha/WahaStatusField.vue` | Campo "Conexão do WhatsApp" na aba Configurações (a cada 15 s) e modal Conectar. |

## 3. Funcionalidades: feitas, parciais e ausentes

| Recurso | WAHA hoje | Observação |
|---|---|---|
| Pareamento por QR | Feito | Pela API do WAHA, com renovação automática. |
| Pareamento por código (telefone) | Ausente | O WAHA tem `auth/request-code`; o fork não usa. |
| Status da conexão, reconectar, desconectar | Feito | E-mail aos administradores uma vez por queda. |
| Texto enviado/recebido | Feito | |
| Imagem, vídeo, áudio, voz, documento | Feito |  |
| Figurinha (sticker) | Parcial | Entra como mídia comum (imagem); envio não existe. |
| Localização, contato (vCard) | Recebe | Envio não existe. |
| Resposta citada | Feito | Nos dois sentidos. |
| Reação | Ausente | Reações recebidas são descartadas (`protocol_message?`); não há envio. |
| Edição e exclusão | Recebe | Do contato e do celular. Edição/exclusão feitas no Chatwoot não vão ao WhatsApp. |
| Recibo de entrega/leitura (das nossas mensagens) | Feito | `message.ack`. |
| Marcar como lida no WhatsApp | Ausente | O Chatwoot não envia "visto" ao contato. |
| Digitando | Ausente | Nem envio nem recebimento. |
| Mensagens enviadas pelo celular | Feito | Selo "Enviada pelo celular", sem reenvio. |
| Duplicidade | Feito | `source_id` + trava Redis; comparação por id curto entre formatos. |
| Grupos, canais, status, listas | Ignorados | Decisão de produto (config `ignore` da sessão). |
| Contatos `@lid` | Parcial | Tenta lid→telefone; se o WAHA não sabe, o contato fica com o lid. |
| Sincronização de contatos/histórico | Ausente | Só o que chega depois do pareamento. |
| Modelos (templates) | Não se aplica | Recusados com aviso claro. |
| Ligações | Ausente | Eventos `call.*` não assinados; WAHA não transporta áudio (ver RESEARCH.md). |
| Vários servidores WAHA | Ausente | Um único `WAHA_API_URL` para a instalação. |

## 4. Ligações da Cloud API (aproveitáveis para o provedor nativo)

| Arquivo | Papel | Reaproveitável? |
|---|---|---|
| `app/models/whatsapp_voice_call.rb` + migração `20261216231500` | Tabela `whatsapp_voice_calls` (conta, caixa, contato, conversa, mensagem, agente, direção, status, SDP, duração, erro, `details`) | **Sim**, com uma coluna aditiva de provedor e o id da ligação do motor em `provider_call_id`. |
| `app/controllers/api/v1/accounts/whatsapp_voice_calls_controller.rb` | Atender (`pre_accept`/`accept`), recusar, encerrar, discar, permissão; trava para um só agente atender | **Sim** no fluxo; a chamada à Meta (`ApiClient`) vira chamada ao provedor. |
| `app/services/whatsapp/voice_calls/notifier.rb` | ActionCable só aos agentes da caixa + linha na conversa | **Sim**, sem mudança. |
| `app/services/whatsapp/voice_calls/webhook_service.rb` | Eventos `calls` da Meta | Não: o nativo terá o seu tradutor de eventos, gravando o mesmo modelo. |
| `app/services/whatsapp/voice_calls/outbound.rb`, `permission_reply.rb` | Regras da Meta para ligar (permissão do cliente, cobrança) | Não se aplica ao nativo (sem permissão da Meta); vira capacidade do provedor. |
| `app/jobs/whatsapp/voice_calls/ring_timeout_job.rb` | 60 s tocando = perdida; 90 s chamando = sem resposta | **Sim**. |
| `useWhatsappVoiceCall.js`, `WhatsappVoiceCallWidget.vue`, `WhatsappCallButton.vue` | WebRTC no navegador: o servidor só repassa a SDP; `iceServers: []` porque a Meta é ICE-lite com IP público | **Sim, quase inteiro**: o motor nativo pode falar o mesmo contrato (oferta/resposta SDP). Muda: precisa de `iceServers` vindos do servidor (STUN/TURN) porque o motor fica atrás do Swarm. |
| `config/locales/whatsapp_voice_calls.*.yml`, `whatsappVoiceCall.json` | Textos en/pt_BR | Sim. |

Conclusão: o desenho atual (navegador fala WebRTC com um "par" remoto; Rails só repassa SDP e
controla estado) é exatamente o contrato que um motor próprio precisa oferecer. O motor nativo
faz o papel da Meta: recebe a ligação do WhatsApp, abre um par WebRTC com o navegador e faz a
ponte do áudio.

## 5. Segurança

Pontos fortes já presentes:
- Chave do WAHA nunca vai ao navegador; `webhook_token` e `hmac_key` fora do JSON da caixa.
- Webhook com token por caixa e HMAC-SHA512 com comparação em tempo constante.
- Nome da sessão gerado no servidor (impede sequestro de sessão de outra conta pela API).
- Download de mídia preso ao host configurado, sem redirecionamento, com limite de tamanho.
- Ligações: token da Meta só no servidor; ActionCable só para membros da caixa; 404/403 fora do escopo.

Riscos da integração atual: avaliados nesta auditoria e registrados na documentação interna do
projeto, fora deste repositório público. O provedor nativo já nasce com os requisitos de SECURITY.md.

## 6. Dívida técnica

- `provider_config` mistura configuração e estado (status, `me_id`, `last_error`) gravados com `update_columns` a cada consulta da tela (a cada 3 s com a tela aberta).
- Estado da sessão é descoberto por consulta (polling) da tela, não por evento empurrado.
- Lid→telefone feito por HTTP síncrono dentro do job de mensagem.
- `validate_provider_switch` proíbe trocar de/para `waha`; uma migração futura WAHA → nativo precisa de uma regra própria.
- `index_channel_whatsapp_on_phone_number` é único na instalação: o mesmo número **não** pode ter uma caixa WAHA e outra nativa ao mesmo tempo. A migração tem de ser "na mesma caixa" (troca de provedor), não "caixa nova".
- Não há `Whatsapp::Providers::BaseService` com capacidades: a interface decide por `provider === 'waha'` em vários lugares (`inboxMixin.js`, `useInbox.js`, `ReplyBox.vue`).
- Ids de mensagem variam conforme o motor do WAHA (WEBJS/NOWEB/GOWS); comparação por "id curto" com `LIKE` (índice não ajuda).

## 7. Conflitos com o upstream

- O upstream mantém `Channel::Whatsapp` com os provedores `default` e `whatsapp_cloud`, e evolui WhatsApp Calling e um canal de voz (Twilio) com modelo `Call`, parte em `enterprise/`. O fork não tem `enterprise/` e criou `whatsapp_voice_calls` próprio (decisão do PR #60). Atualizações do upstream nessa área exigem revisão manual.
- Arquivos centrais tocados (lista na seção 2) são os pontos de conflito mais prováveis. A recomendação da arquitetura é concentrar o código novo em pastas próprias (`app/services/whatsapp/native/`, `services/whatsapp-engine/`) e reduzir o toque no core a ganchos pequenos.

## 8. Dependências externas atuais

| Dependência | Onde | Observação |
|---|---|---|
| WAHA Core (devlikeapro), motor GOWS | Serviço separado, fora do repositório | Ver licença em LICENSING.md. |
| Meta Cloud API (Graph) | Caixas oficiais e ligações oficiais | |
| HTTParty, Down | Gems já do Chatwoot | |
