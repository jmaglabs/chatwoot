# frozen_string_literal: true

# One record of each kind, so that spec/swagger/access_spec.rb can call every route with an id in its address.
# The key is what comes before the id in the path (one or two parts, such as 'crm/campaigns') or the name of the param.
RSpec.shared_context 'with the records of the API reference' do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent) }
  let(:contact) { conversation.contact }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:ai_agent) { create(:crm_ai_agent, account: account) }
  let(:article) { create(:article, account: account, portal: create(:portal, account: account)) }
  let(:whatsapp_inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  # Part of the path => inbox of the channel that the routes are about.
  let(:channel_inboxes) do
    email = create(:channel_email, account: account).inbox
    { 'webmail' => email, 'email_report' => email, 'twilio_voice_calls' => create(:channel_twilio_voice, account: account).inbox,
      '/waha/' => create_waha_channel(account: account).inbox, 'inboxes/{inbox_id}/whatsapp_' => whatsapp_inbox }
  end

  let(:records) { [shared_records, conversation_records, crm_records, lead_records, ai_records, call_records].reduce(:merge) }

  # What only the person who asked for it can see.
  let(:personal_records) { Hash.new { |cache, user| cache[user] = user.is_a?(User) ? create_personal_records(user) : {} } }

  before do
    account.enable_features!(*AccountModules::DEFAULT_ON, 'article_version_history')
    [inbox, *channel_inboxes.values].uniq.each { |visible| create(:inbox_member, inbox: visible, user: agent) }
    create(:crm_funnel_member, funnel: funnel, user: agent)
    # Every system the installation has: an administrator gives them to each person.
    agent.account_users.find_by!(account: account).update!(systems: AccountSystems.available)
  end

  # rubocop:disable Metrics/AbcSize -- a plain list, one line per kind of record
  def shared_records
    { '{account_id}' => account.id, '{conversation_id}' => conversation.display_id, 'inboxes' => inbox.id, 'contacts' => contact.id,
      '{team_id}' => create(:team, account: account).id, '{webhook_id}' => create(:webhook, account: account).id,
      '{custom_filter_id}' => create(:custom_filter, account: account, user: agent).id,
      '{hook_id}' => create(:integrations_hook, account: account).id, '{portal_slug}' => create(:portal, account: account).slug,
      '{portal_id}' => article.portal.slug, '{article_id}' => article.id,
      '{article_id}/versions' => article.versions.create!(account: account, title: article.title, content: article.content).id,
      'agent_bots' => agent_bot.id, 'agents' => create(:user, account: account).id, 'labels' => create(:label, account: account).id,
      'canned_responses' => create(:canned_response, account: account).id, 'automation_rules' => create(:automation_rule, account: account).id,
      'custom_attribute_definitions' => create(:custom_attribute_definition, account: account).id,
      'campaigns' => create(:campaign, account: account).reload.display_id, 'data_exports' => create_data_export.id,
      'whatsapp_flows' => create(:whatsapp_flow, inbox: whatsapp_inbox).id, 'contact_blacklist_entries' => blacklisted_contact_entry.id,
      'short_links' => create(:short_link, account: account).id }
  end

  def conversation_records
    create(:conversation_video_call, conversation: conversation)
    message = create(:message, account: account, conversation: conversation)
    email_thread = create(:conversation, account: account, inbox: channel_inboxes['webmail'])
    create(:message, account: account, conversation: email_thread, inbox: email_thread.inbox)
    { '{message_id}' => message.id, 'messages' => message.id, 'attendance' => conversation.display_id, 'threads' => email_thread.display_id,
      'reminders' => create(:conversation_reminder, conversation: conversation, target_user: agent).id,
      'support_cases' => SupportCase.create!(conversation: conversation, title: 'Prazo', details: 'Confirmar o prazo').id }
  end

  def crm_records
    flow = create(:crm_followup_flow, account: account)
    run = create(:crm_followup_run, flow: flow, conversation: conversation)
    { '{funnel_id}' => funnel.id, 'funnels' => funnel.id, 'stages' => funnel.stages.first.id,
      'tasks' => create(:crm_task, funnel: funnel).id, 'goals' => create(:crm_goal, account: account).id, 'followup_flows' => flow.id,
      'crm_followup_runs' => run.id, 'followup_runs' => run.id, 'crm/campaigns' => create(:crm_campaign, account: account).id }
  end

  def lead_records
    { 'lead_sources' => create(:crm_lead_source, account: account).id, 'lead_rules' => create(:crm_lead_rule, account: account).id,
      'ads' => CrmAd.create!(account: account, source_id: '777001', first_seen_at: 1.day.ago, last_seen_at: 1.day.ago).id,
      'ad_links' => create(:crm_ad_link, account: account, inbox: whatsapp_inbox).id,
      'meta_connection/events' => create(:crm_conversion_event, account: account, status: 'failed').id }
  end

  def ai_records
    version = ai_agent.versions.create!(number: 1, source: 'initial', config: { name: ai_agent.name, instructions: 'Seja breve.' })
    alert = CrmAiBudgetAlert.create!(account: account, month: Time.current.beginning_of_month, percent: 80, budget_cents: 1000, spent_cents: 800)
    { 'ai_agents' => ai_agent.id, '{ai_agent_id}/versions' => version.id, 'ai_budget_alerts' => alert.id,
      'ai_handoffs' => create(:crm_ai_handoff, account: account, conversation: conversation).id,
      'ai_runs' => create(:crm_ai_run, conversation: conversation).id,
      'ai_mcp_accesses' => create(:crm_ai_mcp_access, account: account, created_by: admin).id,
      'knowledge_items' => create(:crm_knowledge_item, account: account).id,
      'knowledge_files' => create(:crm_knowledge_file, account: account, text: 'Trocas em até 30 dias.').id,
      'knowledge_suggestions' => create(:crm_knowledge_suggestion, account: account).id,
      'company_memories' => create(:crm_company_memory, account: account).id,
      'contact_memories' => create(:crm_contact_memory, account: account, contact: contact).id }
  end
  # rubocop:enable Metrics/AbcSize

  def call_records
    call = WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: contact, conversation: conversation, agent: agent,
                                     provider_call_id: 'wacid.1', status: 'completed',
                                     details: { 'recording' => { 'status' => 'ready' }, 'transcript' => { 'status' => 'ready' } })
    call.recording.attach(io: StringIO.new('audio'), filename: 'ligacao.ogg', content_type: 'audio/ogg')
    call.transcript.attach(io: StringIO.new('{"segments":[]}'), filename: 'ligacao.json', content_type: 'application/json')
    twilio_call = create(:twilio_voice_call, inbox: channel_inboxes['twilio_voice_calls'], status: 'in_progress', agent: agent, recording_sid: 'RE1')
    { 'whatsapp_voice_calls' => call.id, 'twilio_voice_calls' => twilio_call.id }
  end

  def create_personal_records(user)
    selection = BulkOperations::Selection.create!(account: account, user: user, type: 'Contact', ids: [contact.id])
    operation = BulkOperations::Operation.create!(account: account, user: user, selection: selection, action: 'add_labels', labels: ['vip'])
    export = conversation.exports.create!(account: account, user: user, status: :completed, expires_at: 1.day.from_now)
    export.file.attach(io: StringIO.new('pdf'), filename: 'conversa.pdf', content_type: 'application/pdf')
    { 'drafts' => create(:mailbox_draft, account: account, user: user).id, 'bulk_operations' => operation.id, 'exports' => export.id }
  end

  def blacklisted_contact_entry
    ContactBlacklist.add!(create(:contact, account: account), created_by: agent)
  end

  def create_data_export
    export = DataExport.create!(account: account, initiated_by: admin, name: 'Contatos', data_type: 'contacts', status: :completed,
                                completed_at: 1.hour.ago, export_options: { columns: ['name'] })
    export.export_file.attach(io: StringIO.new('name'), filename: 'contatos.csv')
    export
  end
end
