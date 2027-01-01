# O que a exportação dos dados da pessoa (LGPD) faz com cada tabela ligada a um
# contato ou a uma conversa. A spec desta classe lê o banco e falha quando
# aparece uma tabela nova sem regra: quem criar a tabela decide aqui se ela entra
# no arquivo (EXPORTED) ou por que fica de fora (IGNORED).
module DataExports::Person::Coverage
  # tabela => seção do arquivo
  EXPORTED = {
    'contact_inboxes' => :channels,
    'conversations' => :conversations,
    'messages' => :conversations,
    'message_reactions' => :conversations,
    'attachments' => :conversations,
    'notes' => :notes,
    'instagram_comments' => :instagram_comments,
    'twilio_voice_calls' => :calls,
    'whatsapp_voice_calls' => :calls,
    'conversation_video_calls' => :video_calls,
    'conversation_reminders' => :reminders,
    'csat_survey_responses' => :satisfaction_surveys,
    'support_cases' => :support_cases,
    'support_case_events' => :support_cases,
    'crm_tasks' => :tasks,
    'crm_lead_marks' => :lead_marks,
    'crm_lead_changes' => :lead_changes,
    'crm_lead_source_events' => :lead_forms,
    'crm_ad_clicks' => :ad_clicks,
    'crm_conversion_events' => :conversion_events,
    'crm_contact_memories' => :ai_memories,
    'crm_ai_handoffs' => :ai_handoffs,
    'crm_knowledge_suggestions' => :knowledge_suggestions,
    'crm_contact_owners' => :person,
    'crm_contact_opt_outs' => :opt_outs,
    'contact_blacklist_entries' => :opt_outs,
    'whatsapp_marketing_preferences' => :opt_outs,
    'crm_campaign_recipients' => :campaigns,
    'crm_followup_runs' => :follow_ups,
    'crm_outbound_messages' => :scheduled_messages
  }.freeze

  ENTERPRISE = 'Tabela de recurso do Enterprise, sem modelo neste fork: fica vazia.'.freeze
  STAFF = 'Dado de trabalho da equipe (leitura, participação, aviso), não da pessoa.'.freeze
  METRICS = 'Só medição interna (tempo, custo, contagem), sem conteúdo da pessoa.'.freeze
  AI_TEAM = 'Conversa e trabalho da equipe com os agentes de IA (uso interno), não é dado fornecido pela pessoa.'.freeze
  CONTROL = 'Controle técnico de fila ou de roteamento, sem conteúdo da pessoa.'.freeze

  IGNORED = {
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
    'conversation_participants' => STAFF,
    'conversation_reads' => STAFF,
    'conversation_co_assignees' => STAFF,
    'conversation_attendance_notices' => STAFF,
    'mentions' => STAFF,
    'crm_contact_ai_blocks' => 'Escolha da equipe (a IA não responde a este contato), sem conteúdo da pessoa.',
    'mailbox_drafts' => STAFF,
    'mailbox_stars' => STAFF,
    'mailbox_thread_states' => STAFF,
    'reporting_events' => METRICS,
    'crm_ai_usages' => METRICS,
    'crm_ai_runs' => METRICS,
    'crm_ai_action_events' => METRICS,
    'crm_ai_action_approvals' => 'Pedido interno para a equipe aprovar uma ação da IA; o que a pessoa informou já sai nas conversas.',
    'message_status_events' => 'Histórico de entrega: o estado final já sai na mensagem.',
    'whatsapp_service_window_events' => 'Histórico da janela de 24 h do WhatsApp: a mensagem, a ligação e o anúncio de cada evento já saem aqui.',
    'automation_rule_pending_executions' => CONTROL,
    'macro_runs' => CONTROL,
    'instagram_comment_automation_runs' => 'Controle das respostas automáticas e das sugestões da IA: o comentário e o que foi enviado já saem.',
    'crm_ai_learning_reads' => CONTROL,
    'crm_contact_memory_reads' => CONTROL,
    'crm_ai_audit_waits' => CONTROL,
    'action_mailbox_inbound_emails' => 'E-mail bruto em processamento (message_id é o do e-mail): o conteúdo vira mensagem.',
    'crm_ai_conversation_agents' => CONTROL,
    'crm_chatbot_runs' => CONTROL,
    'platform_email_deliveries' => 'Registro dos e-mails da plataforma aos usuários (message_id é o do e-mail), sem assunto nem texto.',
    'conversation_exports' => 'Exportação em PDF pedida pela equipe: é cópia das mensagens, que já saem aqui.',
    'crm_ai_audit_reviews' => 'Avaliação interna da qualidade do atendimento (nota e resumo para a equipe), não é dado da pessoa.',
    'crm_ai_team_activities' => AI_TEAM,
    'crm_ai_team_messages' => AI_TEAM,
    'crm_ai_conversation_analyses' => 'Triagem interna da IA (o que falta fazer na conversa, para a equipe), não é dado da pessoa.',
    'lgpd_anonymizations' => 'Registro interno da anonimização (quem, quando e quantidades), sem dado da pessoa.',
    'lgpd_requests' => 'Controle interno do pedido do titular (tipo, prazo e situação).'
  }.freeze
end
