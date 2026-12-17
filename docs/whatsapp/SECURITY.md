# Segurança e privacidade: WhatsApp nativo

Requisitos de segurança do provedor nativo (motor `whatsapp-engine`) e riscos do uso de
WhatsApp não oficial. Riscos da integração atual: documentação interna do projeto (fora deste repositório).

## 1. Riscos de API não oficial (leia antes de aprovar)

| Risco | O que acontece | Mitigação |
|---|---|---|
| Banimento do número | O WhatsApp pode suspender números ligados a clientes não oficiais, principalmente com envio em massa, muitas conversas novas, mensagens repetidas ou denúncias. Vale para WAHA, Evolution, Baileys, whatsmeow e qualquer motor desse tipo. | Uso só em atendimento (cliente fala primeiro ou já é cliente); limites por caixa (`Crm::Outbound`, freios e "bolha máxima" já existentes); nunca ligação automática; aviso claro na criação da caixa; número de teste na prova de conceito. |
| Termos de uso | Os Termos do WhatsApp proíbem acesso por meios automatizados não autorizados. Uso comercial de API não oficial é risco contratual da empresa dona do número. | Decisão do usuário registrada; a Cloud API oficial continua como provedor recomendado para volume e campanhas. |
| Mudança de protocolo | O WhatsApp muda o protocolo sem aviso; bibliotecas não oficiais podem parar por horas ou dias até a correção. Ligações são a parte mais frágil. | Motor versionado e atualizável pela imagem; WAHA mantida como alternativa durante a homologação; monitoramento de "sessões com falha" e alerta; capacidades desligáveis por flag sem novo deploy. |
| Ligações e o telefone | A ligação toca em todos os aparelhos da conta (celular e dispositivos ligados). Quem atender primeiro fica com ela. | Documentar ao atendente; desligar ligações por caixa. |
| Sem garantia do fornecedor | Não há SLA nem suporte da Meta. | Expectativa registrada no ROADMAP e no aceite. |

## 2. Requisitos obrigatórios do provedor nativo

1. **Isolamento multi-tenant**: toda tabela nova com `account_id` (FK `on_delete: :cascade`); consultas escopadas por `Current.account`; fora do escopo = 404. O motor nunca escolhe conta: ele recebe do Rails o id da sessão e devolve eventos com esse id; o Rails confere a dona.
2. **Autorização**: configurar caixa, parear, desconectar e ver diagnóstico = administrador da conta (Pundit). Atender/ligar = agente membro da caixa. Painel global = Super Admin.
3. **Credenciais e sessões criptografadas**: chaves de sessão do WhatsApp (Noise, identidade, pre-keys) ficam no banco do motor com criptografia em repouso (chave mestra só em variável de ambiente do motor). Tokens e segredos no Rails com `encrypts` (ActiveRecord Encryption).
4. **Comunicação entre serviços autenticada**: o motor só escuta na rede interna do Swarm (sem porta pública para a API); Rails → motor com token de serviço (HMAC de requisição ou JWT curto); motor → Rails por webhook interno assinado com HMAC-SHA256 e carimbo de tempo (rejeitar > 5 min) ou por Redis Streams.
5. **Tokens temporários para WebRTC**: o navegador nunca fala com a API do motor. Ele recebe do Rails, por ligação, uma oferta SDP e credenciais TURN de vida curta (padrão `use-auth-secret` do coturn, 5 a 10 min).
6. **Validação de eventos**: assinatura, ids conhecidos, idempotência por id de evento (Redis `SET NX` + chave única no banco).
7. **Gravações**: desligadas por padrão; só com aviso de consentimento tocado ao contato e registrado; arquivos no ActiveStorage (armazenamento S3 já usado) com URL assinada curta; acesso por agente da caixa ou administrador; trilha de auditoria de quem ouviu/baixou.
8. **Limite de taxa**: Rack::Attack nas rotas de pareamento, discagem e diagnóstico; limite de ligações simultâneas por caixa e por conta; limite de mensagens novas por caixa (freios do CRM).
9. **Auditoria**: parear, desconectar, ligar/desligar telefonia, ouvir/baixar gravação, mudar permissões → `audit_logs` do Chatwoot (ou tabela própria aditiva).
10. **Sem vazamento**: logs estruturados sem conteúdo de mensagem, sem número completo (mascarar), sem SDP com IPs internos em logs de nível info.
11. **Retenção**: gravações e logs técnicos com prazo configurável (padrão sugerido: gravação 90 dias, logs técnicos 30 dias, como a auditoria de webhooks); exclusão por job idempotente.
12. **LGPD**: base legal e aviso de gravação definidos pelo usuário; exportação/exclusão de dados do contato inclui ligações e gravações.
13. **Proibido**: discagem automática, robocall, campanhas de voz, ligações sem ação de um atendente. O botão Ligar só existe para agente humano e respeita limites.
14. **Nada global no frontend**: nenhuma chave do motor, do TURN estático ou do Super Admin chega ao navegador.

## 3. Superfície de ataque do motor

| Entrada | Proteção |
|---|---|
| API interna do motor | Rede interna, token de serviço, sem CORS, sem painel. |
| Webhook interno para o Rails | HMAC + carimbo de tempo + id de evento único. |
| WebRTC (UDP/TCP de mídia) | DTLS-SRTP obrigatório (padrão do WebRTC); portas de mídia limitadas; TURN com credencial curta. |
| Conexão com o WhatsApp | Feita pela biblioteca (Noise + Signal); o motor nunca aceita conexões de fora para a sessão. |
| Arquivo de sessão | Banco do motor criptografado; backup criptografado (mesma política dos dumps do Chatwoot). |
