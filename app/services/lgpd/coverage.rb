# What the LGPD anonymization (Lgpd::ContactAnonymizer) does with each table
# linked to a contact, a conversation or a message. The spec reads the database
# and fails when a new table has no rule here: whoever creates it decides.
module Lgpd::Coverage
  MASKED = 'Texto livre com os dados pessoais mascarados.'.freeze
  KEPT = 'Fica como está: só números, datas, situação ou vínculo, sem dado pessoal.'.freeze
  ENTERPRISE = 'Tabela de recurso do Enterprise, sem modelo neste fork: fica vazia.'.freeze

  RULES = {
    'contact_inboxes' => 'ID do canal trocado por código aleatório e token novo.',
    'conversations' => 'Atributos mascarados; navegador e página de origem apagados. Situação e datas ficam.',
    'instagram_comment_automation_runs' => 'ID da pessoa trocado por código; texto da IA mascarado e sugestão pendente descartada.',
    'messages' => 'Texto mascarado; anexo removido vira "[anexo removido (LGPD)]".',
    'attachments' => 'Apagados, com o arquivo.',
    'notes' => MASKED,
    'instagram_comments' => 'Perfil e ID de quem comentou apagados; texto mascarado, também nas respostas. O comentário fica no Instagram.',
    'twilio_voice_calls' => 'Números e detalhes mascarados. Data, duração e resultado ficam. Gravação e texto dela apagados; original na Twilio.',
    'whatsapp_voice_calls' => 'Gravação e transcrição apagadas; dados técnicos da chamada (SDP) apagados.',
    'conversation_video_calls' => KEPT,
    'conversation_reminders' => 'Pendentes cancelados; nota mascarada.',
    'csat_survey_responses' => 'Comentário e nota da revisão mascarados; a nota (1 a 5) fica.',
    'support_cases' => MASKED,
    'support_case_events' => MASKED,
    'crm_tasks' => 'Título e descrição mascarados; etapa, valor, datas e responsável ficam.',
    'crm_lead_marks' => MASKED,
    'crm_lead_changes' => MASKED,
    'crm_lead_source_events' => 'Respostas do formulário e IP apagados.',
    'crm_ad_clicks' => 'Código do clique apagado; o anúncio de origem fica.',
    'crm_conversion_events' => 'Código do clique apagado; o evento já enviado fica.',
    'crm_contact_memories' => 'Apagadas.',
    'crm_ai_handoffs' => MASKED,
    'crm_knowledge_suggestions' => MASKED,
    'crm_contact_owners' => KEPT,
    'conversation_co_assignees' => KEPT,
    'conversation_attendance_notices' => KEPT,
    'crm_ai_learning_reads' => KEPT,
    'crm_contact_memory_reads' => KEPT,
    'crm_ai_audit_waits' => KEPT,
    'crm_ai_conversation_analyses' => 'Motivo e próximo passo escritos pela IA mascarados; situação e datas ficam.',
    'crm_contact_opt_outs' => 'Fica: a pessoa continua sem receber mensagens automáticas por este contato.',
    'contact_blacklist_entries' => 'Fica: a pessoa continua sem receber nada. Motivo mascarado; telefone e e-mail só como código (hash).',
    'crm_contact_ai_blocks' => 'Fica: a IA continua sem responder a este contato. Guarda só quem marcou e quando.',
    'whatsapp_marketing_preferences' => KEPT,
    'crm_campaign_recipients' => 'Envios pendentes cancelados.',
    'crm_followup_runs' => 'Em andamento cancelados; estado mascarado.',
    'crm_outbound_messages' => 'Na fila cancelados; texto mascarado.',
    'calls' => ENTERPRISE,
    'campaign_recipients' => ENTERPRISE,
    'applied_slas' => ENTERPRISE,
    'sla_events' => ENTERPRISE,
    'captain_faq_observations' => ENTERPRISE,
    'captain_message_reports' => ENTERPRISE,
    'conversation_monitor_automation_deliveries' => ENTERPRISE,
    'conversation_monitor_evaluations' => ENTERPRISE,
    'conversation_monitor_work_items' => ENTERPRISE,
    'conversation_outcomes' => ENTERPRISE,
    'copilot_review_findings' => ENTERPRISE,
    'conversation_participants' => KEPT,
    'conversation_reads' => KEPT,
    'mentions' => KEPT,
    'mailbox_drafts' => 'Rascunho da equipe, fora do alcance da anonimização.',
    'mailbox_stars' => KEPT,
    'mailbox_thread_states' => KEPT,
    'reporting_events' => KEPT,
    'crm_ai_usages' => KEPT,
    'crm_ai_runs' => 'Passos da IA mascarados; custo e resultado ficam.',
    'crm_ai_action_events' => KEPT,
    'crm_ai_action_approvals' => 'Valores que a ação enviaria mascarados; o pedido ainda sem resposta é recusado.',
    'message_reactions' => 'Só o emoji, a data e quem da equipe reagiu.',
    'message_status_events' => 'Erro do provedor mascarado.',
    'whatsapp_service_window_events' => 'Detalhes mascarados.',
    'automation_rule_pending_executions' => KEPT,
    'macro_runs' => 'Em espera canceladas; só guarda os passos da macro, sem dado pessoal.',
    'action_mailbox_inbound_emails' => 'E-mail bruto em processamento: o Rails apaga em 30 dias.',
    'crm_ai_conversation_agents' => KEPT,
    'crm_chatbot_runs' => 'Estado mascarado.',
    'platform_email_deliveries' => KEPT,
    'conversation_exports' => 'PDF da conversa apagado.',
    'crm_ai_team_activities' => 'Atividades da Equipe de IA ligadas à conversa ou com dado da pessoa: resumo e dados mascarados.',
    'crm_ai_team_messages' => 'Conversa com a Equipe de IA ligada à conversa ou com dado da pessoa: texto mascarado.',
    'crm_ai_audit_reviews' => 'Resumo, sugestão, trecho e dados da ligação mascarados; as notas da avaliação ficam.',
    'lgpd_anonymizations' => 'O próprio registro da anonimização: quem, quando, motivo e quantidades.',
    'lgpd_requests' => 'Registro do pedido do titular: fica, para provar o atendimento.'
  }.freeze

  # Tables without a link to the contact that may still carry personal data.
  UNLINKED = {
    'inbound_webhook_deliveries' => 'Registros de webhook recebidos (30 dias): mascarados quando trazem telefone, e-mail, ID do canal ou ' \
                                    'identificador da pessoa.',
    'outbound_webhook_deliveries' => 'Registros de webhook enviados pela conta (30 dias): mascarados do mesmo jeito.',
    'notifications' => 'Notificações das conversas da pessoa: dados extras (meta) mascarados; o texto vem da mensagem já mascarada.',
    'google_business_reviews' => 'Avaliações públicas do Google (nome público, nota e texto), sem ligação com um contato: cópia de até 30 dias, ' \
                                 'apagada antes ao tirar o perfil, desconectar ou quando a avaliação sai do Google. O original só a própria ' \
                                 'pessoa apaga, no Google.',
    'google_business_review_suggestions' => 'Resposta que a IA escreveu para uma avaliação pública do Google, sem ligação com um contato: apagada ' \
                                            'junto com a cópia da avaliação.'
  }.freeze
end
