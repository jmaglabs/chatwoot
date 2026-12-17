# Pesquisa comparativa: bibliotecas e projetos para WhatsApp e ligações não oficiais

Fase 2 da missão. Feita em 16/12/2026 com clones locais numa máquina de desenvolvimento, leitura de código e
API pública do GitHub. **Nada foi compilado, executado ou conectado ao WhatsApp.** Nenhum código
de terceiros foi copiado para o fork.

Legenda:
- **Provado no código**: o caminho existe e está ligado (arquivo e função citados). Não quer dizer
  que foi visto funcionando no WhatsApp.
- **Declarado**: só README, changelog ou issue dizem.
- **Precisa de PoC**: só um teste real com número autorizado responde.

Números de estrelas e issues são aproximados (a cota da API do GitHub acabou durante a coleta).

## 1. Resumo

| Pergunta | Resposta curta |
|---|---|
| O WAHA (GOWS) faz ligação com áudio? | **Não.** Só eventos (`call.received`, `call.accepted`, `call.rejected`) e recusar. O mantenedor recusou um PR de VoIP: *"It's a surefire way to get banned by Meta"* (PR #2128, 27/06/2026). |
| O whatsmeow faz ligação? | **Não.** Só recebe eventos de ligação e envia `RejectCall`. O PR #1201 (controle de ligação) está aberto desde julho, com conflitos e sem revisão. |
| Uma sessão só para mensagem e ligação é possível? | **Sim, no código.** Dois projetos independentes fazem isso sobre o mesmo cliente whatsmeow: meowcaller e AstraCalls. Ligação com áudio estável **precisa de PoC**. |
| Quem tem áudio de ligação em Go? | meowcaller (MIT, Go puro) e AstraCalls (AGPL, Go + biblioteca C). A referência de todos é o whatsapp-rust (MIT, Rust). |
| Melhor base para o motor próprio | whatsmeow (mensagens, maduro) + módulo de ligação derivado do meowcaller + pion/webrtc para o navegador. |

## 2. Projetos avaliados

### 2.1 chatwoot/chatwoot (upstream)
- Licença: MIT fora de `enterprise/`; `enterprise/` tem licença paga. Cerca de 41 mil estrelas, versões mensais.
- Ligações WhatsApp (Cloud API) e Twilio: **todo o backend está em `enterprise/`** (controllers, serviços,
  modelo `Call`). Só a tabela `calls`, o `voice_enabled?` e o frontend Vue são MIT.
- O navegador faz WebRTC direto com a Meta; o servidor só repassa SDP. Mesmo desenho do fork.
- Para o fork: não copiar nada de `enterprise/`. O fork já tem backend próprio (`whatsapp_voice_calls`, PR #60).

### 2.2 devlikeapro/waha (+ GOWS)
- Licença: Apache-2.0. Cerca de 8 mil estrelas, cerca de 2 versões por mês (2026.11.1 em 02/12). Um mantenedor principal.
- Desde 2026.6 os recursos "Plus" estão no Core gratuito.
- GOWS: código aberto em `devlikeapro/gows-plus` (Apache-2.0, Go, fork próprio do whatsmeow), mas o
  Dockerfile do WAHA **baixa um binário pronto** (gows-plus v1.0.50 para a 2026.11.1).
- Provado no código: webhooks com HMAC-SHA512, chave de API (também aceita na URL), mídia local/S3/Postgres.
- Ligações: só eventos e `POST /api/:session/calls/reject`. Nenhum código de mídia em WAHA nem em gows-plus.
- Issues abertas relevantes: #2238 (pedido de integração com meowcaller; um usuário diz rodar
  GOWS + meowcaller em produção, **declarado**), #2226 (recusar não para de tocar em alguns casos),
  #2029 (oferta de ligação não chega após reiniciar).

### 2.3 tulir/whatsmeow
- Licença: MPL-2.0. Cerca de 8,1 mil estrelas, 158 commits em 6 meses (114 do Tulir). **Sem versões**: fixar commit.
- Provado no código:
  - pareamento por QR (`GetQRChannel`) e por código (`PairPhone`);
  - várias sessões em Postgres (`store/sqlstore`);
  - reconexão automática (`EnableAutoReconnect`, eventos `Connected`, `Disconnected`, `LoggedOut`, `StreamReplaced`);
  - mídia (envio e download), reações, edição, exclusão, recibos, "visto", presença e digitando, sincronização de histórico;
  - ligações: só os eventos `CallOffer`, `CallAccept`, `CallPreAccept`, `CallTransport`, `CallTerminate`,
    `CallReject`, `CallOfferNotice`, `CallRelayLatency` e o envio de `RejectCall` (`call.go:106`).
- Ganchos `DangerousInternals()` (`SendNode`, `WaitResponse`, `EncryptMessageForDevice`, `DecryptDM`):
  é por eles que as bibliotecas de ligação usam a mesma sessão.
- Riscos: API muda no `main`; ganchos "Dangerous" são instáveis por definição.

### 2.4 purpshell/meowcaller
- Licença: MIT. Cerca de 300 estrelas; 280 de 282 commits de uma pessoa (Rajeh Taher). Sem versões. Último commit 08/12/2026.
- Provado no código:
  - recebe um `*whatsmeow.Client` existente: **mesma sessão** das mensagens;
  - atender, recusar, desligar, ligar (`OnIncomingCall`, `Answer`, `Call`, `Hangup`, `SetMuted`);
  - codec MLow em Go puro (16 kHz, quadros de 60 ms), relay do WhatsApp via pion, STUN, SRTP fim a fim e por salto;
  - vetores de teste (KAT) para criptografia, STUN, RTP e codec;
  - interface de áudio simples (`AudioSource.ReadFrame`, `AudioSink.WriteFrame`): é aqui que entra a ponte com o navegador.
- Problemas (provados no código ou em issues):
  - desde o commit `0eebabe` (set/2026) importa `github.com/polymorfa/hypermeow` (fork de uma empresa)
    no lugar do whatsmeow oficial; o README está desatualizado. Os tipos não batem com o whatsmeow oficial;
  - altera um campo privado do whatsmeow por `reflect`/`unsafe` (quebra se o whatsmeow mudar por dentro);
  - Opus no fio não implementado (sempre MLow);
  - issues de ligação **recebida sem áudio ou com áudio cortado** (#22, #24, #36, #37, #40); correção proposta no PR #74 (11/12, não aceito);
  - #56: com login de "Android" a ligação não conecta; só funciona como cliente web.
- Saídas para usar: fixar um commit anterior ao `0eebabe`, ou manter cópia interna com os imports
  trocados de volta para o whatsmeow oficial (o commit foi só troca de caminho).

### 2.5 AstraOnlineWeb/AstraCalls
- Licença: **AGPL-3.0** (partes herdadas do WaCalls em MIT). Cerca de 170 estrelas; 383 commits, quase todos de um fornecedor. v1.1.8 em 07/12/2026.
- Provado no código:
  - whatsmeow **oficial** e um único cliente por sessão que trata mensagens **e** ligações (`cmd/server/session.go`, `handleEvent`);
  - pilha de VoIP própria (sinalização, SRTP, relay), ponte pion WebRTC com o navegador e alternativa por WebSocket (PCM16);
  - integração com Chatwoot por caixa API + webhook e widget de ligação; SIP; gravação.
- Codec: MLow por **cgo** com a biblioteca C `edgardmessias/opus_mlow` (engenharia reversa, 0 estrelas).
  Binários prontos `.so`/`.dll` **commitados** em `native/` (origem não documentada).
- Falhas de segurança provadas no código: chave de API opcional; webhook do Chatwoot sem autenticação que
  envia mensagem para o número vindo no corpo; SSRF em anexos; chave aceita na URL; CORS `*`; extensão
  de navegador com domínio do fornecedor fixo. Existe clone falso com malware (aviso no próprio repositório).
- Uso: **só como referência de estudo**. Não copiar código (AGPL).

### 2.6 rodrigoinhaia/WaCalls
- Licença: MIT. Cópia sem atividade do `JotaDev66/WaCalls` v1.0.0 (25/06/2026).
- Só ligações (sem mensagens), whatsmeow + pion, codec MLow copiado do meowcaller. Sem autenticação, CORS `*`,
  `iceServers: []` (só rede local).
- Uso: demonstração. Ao lado do WAHA seria **um segundo dispositivo** no mesmo número.

### 2.7 pion/webrtc (+ pion/opus, pion/turn)
- Licença: MIT. Cerca de 17 mil estrelas, versões frequentes (v4.2.30 em 13/12). Maduro.
- Serve para a perna navegador ↔ motor: recebe o microfone do agente (`OnTrack`) e devolve o áudio do cliente.
  Suporta porta única UDP/TCP e IP público fixo (útil no Docker Swarm). AstraCalls usa exatamente isso (provado no código).
- Conversão de áudio obrigatória: navegador usa Opus 48 kHz em quadros de 20 ms; WhatsApp usa MLow 16 kHz em 60 ms.
  Opções: pion/opus v0.2.0 (Go puro, muito novo: PoC), `hraban/opus` (cgo + libopus), ou PCM16 por WebSocket.
- TURN: começar com porta única no motor; coturn (BSD-3) só se a rede dos agentes exigir.

### 2.8 Outros encontrados

| Projeto | Licença | Ligação com áudio | Observação |
|---|---|---|---|
| oxidezap/whatsapp-rust | MIT | Sim (provado no código, Rust) | Referência de todos; versões com tag (v0.8.0). Base do `baileys-voip`. Em Rust: exigiria segunda sessão ou trocar o motor de mensagens. **Plano B.** |
| WhiskeySockets/Baileys | MIT | Núcleo: não. `baileys-voip` (WASM do whatsapp-rust): sim, declarado | Node.js, fora do plano Go. |
| evolution-api / evolution-go | Apache-2.0 **com condições extras** (aviso e logo) | Não. Ligação real só pelo wavoip (serviço pago que recebe controle da sessão) | Inadequado. |
| asternic/wuzapi | MIT | Não (só repassa eventos) | |
| aldinokemal/go-whatsapp-web-multidevice | MIT | Sim, mas o áudio roda num **binário baixado** sem código no repositório | Evitar. |
| SheIITear/baileys-caller, zakiego/go-whatsapp-call | MIT | Usam o WASM do próprio WhatsApp ou de origem desconhecida | **Evitar** (direito autoral). |
| wavoip, green-api | Clientes MIT de serviço pago | Áudio no serviço deles | Pago e terceiro com acesso à sessão. Fora. |
| shridarpatil/tring | Apache-2.0 | API oficial (SIP da Meta) | Não é não oficial. |
| fenleon/whatsmeow-voip, Ribelio/wa-sip | MPL / MIT | Incompleto / sobre meowcaller | Imaturos. |

## 3. Matriz comparativa

| | WAHA + GOWS (hoje) | whatsmeow + meowcaller (recomendado) | AstraCalls | whatsapp-rust |
|---|---|---|---|---|
| Licença | Apache-2.0 | MPL-2.0 + MIT | **AGPL-3.0** | MIT |
| Mensagens | Sim, maduro | Sim, maduro (whatsmeow) | Sim, mais novo | Sim |
| Atender/ligar com áudio | **Não** | Sim no código (PoC) | Sim no código (PoC) | Sim no código (PoC) |
| Uma sessão para tudo | n/a | **Sim** | **Sim** | Sim, mas em Rust |
| Código nativo (C) | binário baixado | **não** (Go puro) | cgo + `.so` commitado | opcional (libopus) |
| Dentro do nosso repositório | Não | Sim | Não (AGPL) | Não |
| Mantenedores | 1 | 1 + 1 | 1 fornecedor | 1 principal |
| Segurança padrão | Boa | Nossa (a construir) | Fraca | n/a (biblioteca) |

## 4. O que está provado e o que precisa de PoC

Provado no código (leitura):
- whatsmeow cobre todas as funções de mensagem que o fork usa hoje no WAHA e mais (reação, "visto", digitando, código de pareamento).
- Um cliente whatsmeow pode carregar mensagens e ligações ao mesmo tempo (meowcaller e AstraCalls).
- pion consegue terminar o WebRTC do navegador em Go.
- O widget de ligação do fork já fala oferta/resposta SDP com um par remoto.

Precisa de PoC (só com número autorizado):
1. Ligação **recebida** com áudio nos dois sentidos, estável por vários minutos (ponto fraco conhecido do meowcaller).
2. Ligação **feita** com áudio.
3. Mensagens continuam durante a ligação (mesma sessão).
4. Atraso fim a fim aceitável (60 ms de quadro + 120 ms de buffer + WebRTC).
5. Conversão Opus ↔ MLow em Go puro com qualidade aceitável.
6. Celular principal e outros aparelhos tocam juntos: "atendida em outro aparelho" tratada.
7. Efeito do número de aparelhos ligados (declarado no AstraCalls: com mais de 4, só o celular toca).
8. Estabilidade da sessão por vários dias.

## 5. Fontes

Repositórios clonados em 16/12/2026: tulir/whatsmeow (`6986d870`), purpshell/meowcaller (`59cb690`),
AstraOnlineWeb/AstraCalls (`b13ea93`), rodrigoinhaia/WaCalls (`edeb31f`), devlikeapro/waha (2026.11.1),
devlikeapro/gows-plus (v1.0.51), chatwoot/chatwoot (`develop`), EvolutionAPI/evolution-api,
pion/webrtc, oxidezap/whatsapp-rust. Relatórios completos da pesquisa (em inglês) ficaram na documentação interna do projeto (não commitados).
