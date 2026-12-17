# Roteiro: fases 1 a 10

Estimativas em dias de trabalho de desenvolvimento (Jarvis), sem contar espera por revisão da
Friday, aprovações e testes do usuário. São ordens de grandeza, revistas ao fim da PoC.

## 1. Fases

| Fase | Entrega | Complexidade | Esforço | Depende de | Portão para seguir |
|---|---|---|---|---|---|
| 1. Diagnóstico | AUDIT.md | Baixa | feito | — | — |
| 2. Pesquisa | RESEARCH.md, LICENSING.md | Média | feito | — | Aprovação do usuário |
| 3. Prova de conceito | Motor mínimo isolado (fora do fork) com mensagem + ligação na mesma sessão; POC-RESULTADO.md | **Alta** | 4 a 7 dias | Números de teste A e B, autorização | Passos P1–P9 (TESTING.md). Se P4/P5 falharem: plano B. |
| 4. Arquitetura | ARCHITECTURE.md revisto com os números da PoC; contratos (OpenAPI dos endpoints e JSON Schema dos eventos) | Média | 2 dias | Fase 3 | Revisão da Friday + aprovação do usuário |
| 5. Mensageria | `services/whatsapp-engine` (sessão, mensagens, mídia, eventos) + provedor `whatsapp_native` no Rails, paridade com WAHA | Alta | 8 a 12 dias | Fase 4 | Matriz de paridade 100% do que o WAHA faz hoje; testes verdes |
| 6. Telefonia | Módulo `calls` + ponte WebRTC + adaptador no `WhatsappVoiceCallsController`; STUN/TURN | **Muito alta** | 8 a 15 dias | Fase 5 | Critérios de áudio (TESTING.md §3) |
| 7. Interface | Pareamento por QR e código, status, capacidades no frontend, reação, digitando, widget com iceServers | Média | 4 a 6 dias | Fases 5 e 6 | Testes Vitest + roteiro manual |
| 8. Administração | Super Admin › WhatsApp nativo (URL do motor, limites, saúde), permissões, métricas, alertas, auditoria | Média | 3 a 5 dias | Fase 5 | Revisão de segurança |
| 9. Homologação | Testes funcionais, de segurança, carga e 7 dias de estabilidade com número de teste | Média | 7 a 10 dias corridos (pouco esforço diário) | Fases 5–8 | Critérios de aceitação todos verdes |
| 10. Migração | Troca WAHA → nativo por caixa, com volta | Média | 2 a 4 dias + acompanhamento | Fase 9 | Rollback testado; aprovação do usuário por caixa |

Total aproximado depois da aprovação: **6 a 10 semanas** corridas, contando revisões. A mensageria
(fase 5) pode ir para produção antes da telefonia, se o usuário quiser (as fases 5, 7, 8 sem as
ligações já substituem o WAHA).

Custo em dinheiro: **nenhum serviço pago** é necessário. O motor roda no servidor atual (estimativa
inicial: menos de 150 MB de memória com 10 sessões paradas; medir na PoC). Ligações gastam CPU com a
conversão de áudio (medir na PoC). coturn só se a rede dos agentes exigir. Custo do usuário: chip
e aparelho de teste.

## 2. Riscos e mitigação

| Risco | Prob. | Impacto | Mitigação |
|---|---|---|---|
| **Banimento do número** (cliente não oficial) | Média | Alto | Só números que a empresa aceita perder; sem disparo em massa; respeitar ritmo humano; nunca ligar automaticamente; manter a Cloud API oficial como opção para números críticos. |
| **Termos de uso do WhatsApp** | Certa (é violação) | Alto (comercial/legal) | Aceite expresso do usuário; aviso no Super Admin ao ativar o provedor. |
| **Mudança de protocolo** pela Meta | Alta (ao longo do ano) | Médio a alto | whatsmeow costuma corrigir em dias; fixar commit e atualizar por PR com testes; alertas de queda de sessão; WAHA continua disponível como alternativa durante a transição. |
| Áudio de ligação recebida falhar (problema conhecido do meowcaller) | Média | Alto para telefonia | PoC antes de tudo; aplicar a correção do PR #74; plano B whatsapp-rust. |
| Bibliotecas de um mantenedor só (whatsmeow, meowcaller) | Alta | Médio | Cópia interna do módulo de ligações (podemos corrigir sozinhos); testes KAT; acompanhar upstream mensalmente. |
| meowcaller preso ao fork hypermeow | Certa | Médio | Trocar imports de volta para o whatsmeow oficial na cópia interna. |
| Ganchos internos do whatsmeow mudarem (`DangerousInternals`, campo privado) | Média | Médio | Preferir só a API pública `DangerousInternals` (como o AstraCalls faz) e remover o `reflect/unsafe`; teste de regressão a cada atualização. |
| Codec MLow (engenharia reversa) | Baixa a média | Alto (jurídico) | Revisão jurídica antes de ligações em produção. |
| Aparelhos tocando ao mesmo tempo / "atendida em outro aparelho" | Alta | Baixo | Tratar `accepted_elsewhere` e encerrar o toque no Chatwoot. |
| Rede dos agentes bloqueia UDP | Média | Médio | Porta única TCP no motor; coturn com TLS 443 se preciso. |
| Conflitos com o upstream | Média | Médio | Código novo em pastas próprias; ganchos pequenos no core. |
| Perda das chaves da sessão (banco do motor) | Baixa | Médio (repareamento) | Backup do banco do motor junto do backup do Chatwoot. |

## 3. Plano B

Se a PoC mostrar que o áudio do meowcaller não fica estável mesmo com correções:
1. Motor de ligações em Rust com o whatsapp-rust (MIT), **mantendo as mensagens no whatsmeow**:
   seria um segundo dispositivo ligado ao mesmo número (perde a sessão única).
2. Ou mover também as mensagens para o whatsapp-rust (sessão única, mas troca de linguagem e mais risco).
3. Ou entregar só a mensageria nativa (fases 5, 7, 8, 10) e manter ligações pela Cloud API oficial.

A decisão volta ao usuário com os números da PoC.

## 4. WAHA durante e depois

- O WAHA **continua funcionando** do jeito que está durante todo o desenvolvimento. Nada do provedor WAHA é removido.
- O provedor nativo entra desligado (`WHATSAPP_NATIVE_ENABLED=false`) e é ativado por instalação no Super Admin.
- Migração por caixa (o índice único de telefone impede duas caixas com o mesmo número):
  1. Backup do banco e anotação do `provider_config` da caixa.
  2. Desconectar a sessão no WAHA (logout) para liberar a vaga de aparelho.
  3. Trocar o provedor da caixa para `whatsapp_native` (regra nova permitindo só WAHA ↔ nativo, com o mesmo número).
  4. Parear no motor (QR ou código); conversas, contatos e histórico continuam na mesma caixa.
  5. Conferir mensagens nos dois sentidos.
  6. Volta: trocar o provedor de volta para `waha` e parear de novo no WAHA (menos de 5 minutos).
- Remover o WAHA só depois de todas as caixas migradas, 30 dias sem uso e aprovação do usuário.
