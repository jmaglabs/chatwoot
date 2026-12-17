# Testes, prova de conceito e critérios de aceitação

Regras: o servidor de produção não recebe bancada nem teste. Testes automatizados rodam no
GitHub Actions; a prova de conceito roda numa máquina de desenvolvimento isolada (fora da produção) **só com número de
teste autorizado pelo usuário**. Nunca parear, ligar ou mandar mensagem para número de cliente.

## 1. Prova de conceito (fase 3)

Objetivo: provar, com uma única sessão de dispositivo ligado, mensagem + ligação recebida +
ligação feita com áudio nos dois sentidos, antes de escrever qualquer código no fork.

Onde: pasta isolada fora do repositório, na máquina de desenvolvimento, sem
dados de produção, sem porta aberta para a internet além do necessário ao WebRTC durante o teste.

Pré-requisitos do usuário:
- **Número A (teste, da empresa)**: chip dedicado, com WhatsApp no celular, que será pareado ao motor.
- **Número B (teste, pessoal autorizado)**: outro celular para mandar mensagens e ligar para A.
- Autorização escrita para o tempo do teste (sugestão: 2 a 3 dias).

Roteiro (cada passo com evidência: log do motor, gravação de 10 s do áudio dos dois lados, print):

| # | Passo | Passa se |
|---|---|---|
| P1 | Parear A por QR no motor | Sessão "conectada" e reconecta sozinha após reiniciar o processo. |
| P2 | Parear por código de 8 dígitos (outro dispositivo de teste) | Pareia sem QR. |
| P3 | B → A texto, imagem, áudio; A → B texto, imagem, voz | Tudo chega, ids e recibos corretos. |
| P4 | B liga para A; o motor atende e faz ponte com o navegador (página de teste local) | Áudio audível nos dois sentidos, atraso < 400 ms percebido, 3 minutos sem queda. |
| P5 | Motor liga de A para B a partir do navegador | B toca, atende, áudio nos dois sentidos. |
| P6 | Durante a ligação, B manda mensagem e A responde | Mensagem e ligação na **mesma sessão** sem queda. |
| P7 | Recusar, deixar tocar até perder, desligar de cada lado | Estados corretos (recusada, perdida, encerrada) e duração. |
| P8 | Matar o processo do motor no meio de uma ligação | Ligação encerra limpa; sessão volta sozinha; mensagens seguintes chegam. |
| P9 | Medir CPU e memória com 1 ligação e com 5 sessões pareadas paradas | Números registrados (base para dimensionar). |

Resultado: relatório `docs/whatsapp/POC-RESULTADO.md` com o que passou, o que falhou e a decisão
"segue / muda de motor / para". Se P4 ou P5 falharem, a recomendação de telefonia muda (ver
ROADMAP.md, plano B).

## 2. Testes automatizados (fases 5 a 9)

| Camada | Ferramenta | Cobertura mínima |
|---|---|---|
| Rails | RSpec | Modelos novos, serviços do provedor nativo, tradutor de eventos (com eventos gravados e anonimizados da POC), requests com 401/403/404 por conta e caixa, idempotência (mesmo evento 2x = 1 mensagem). |
| Motor Go | `go test` + `-race` | Sessões, fila de envio, tradução de eventos, máquina de estados da ligação, assinatura dos webhooks. Cliente WhatsApp simulado (interface), nunca conexão real no CI. |
| Áudio | `go test` com pion em loopback | Ponte RTP: navegador simulado ↔ motor ↔ lado WhatsApp simulado; jitter, perda e reconexão de ICE. |
| Frontend | Vitest | Composable de ligação com provedor nativo, widget, telas de pareamento e diagnóstico. |
| Contrato | JSON Schema dos eventos motor→Rails | Mesmo schema validado nos dois lados (Go e RSpec). |
| Lint | RuboCop, ESLint, `golangci-lint` | Limpos. |
| Imagem | GitHub Actions | Build da imagem do motor, `HEALTHCHECK`, varredura de vulnerabilidades. |

## 3. Homologação (fase 9), com número de teste

Mensagens (todas as da seção 7 da missão), ligações recebidas e feitas, áudio nos dois sentidos,
mensagens durante ligação, 3 ligações simultâneas em caixas diferentes, reinício dos containers,
persistência de sessão, queda de rede (desligar a rede do motor 60 s), isolamento entre duas
contas, permissões de agente, Chrome/Firefox/Edge/Safari, duplicidade de eventos, atualização
e volta (rollback) da imagem do motor.

## 4. Critérios objetivos de aceitação

| Área | Critério |
|---|---|
| Sessão | Reconecta sozinha em até 60 s após queda de rede ou reinício; 7 dias seguidos conectada no número de teste sem novo QR. |
| Mensagens | 100% dos tipos da paridade WAHA (AUDIT.md, seção 3) passam; 0 duplicadas em 1.000 eventos repetidos; mensagem recebida aparece em até 3 s (p95). |
| Ligação recebida | Toca no Chatwoot em até 2 s após tocar no celular; atendimento pelo navegador com áudio nos dois sentidos; sem queda em 10 ligações de 5 min. |
| Ligação feita | Discagem pelo botão da conversa; B toca em até 5 s; áudio nos dois sentidos. |
| Qualidade | Atraso boca-ouvido < 400 ms (p95) em rede comum; perda de pacote < 3%. |
| Mesma sessão | Mensagens e ligações do mesmo número pela mesma sessão, sem segundo pareamento. |
| Isolamento | Testes automáticos de 404 cruzado entre contas em todas as rotas novas. |
| Recursos | Motor < 150 MB de memória com 10 sessões paradas; < 15% de 1 núcleo por ligação em andamento (a medir na POC; meta revisada com os números reais). |
| Operação | Health check do motor no orquestrador; atualização e volta da imagem em < 5 min sem perder sessões. |
| Segurança | Nenhum segredo no navegador; webhooks sem assinatura recusados; revisão da Friday (QA) aprovada. |
