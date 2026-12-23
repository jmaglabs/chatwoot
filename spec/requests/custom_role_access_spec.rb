require 'rails_helper'

# Each role is refused by the server, whatever the screen shows: conversations, contacts, companies,
# lists, search, counts, exports, calls, live events, notifications, CRM, Atendimento, Webmail and reports.
RSpec.describe 'Access of a custom role', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:permissions) { %w[conversation_participating_manage conversation_reply conversation_assign] }
  let(:custom_role) { create(:custom_role, account: account, permissions: permissions) }
  let(:account_user) { agent.account_users.find_by(account: account) }

  let!(:mine) { conversation_of(agent) }
  let!(:unassigned) { conversation_of(nil) }
  let!(:of_colleague) { conversation_of(colleague) }

  before { account_user.update!(custom_role: custom_role) }

  def conversation_of(assignee)
    [agent, colleague].each { |user| InboxMember.find_or_create_by!(inbox: inbox, user: user) }
    create(:conversation, account: account, inbox: inbox, assignee: assignee, contact: create(:contact, account: account, name: 'Ana Souza'))
  end

  def api(verb, path, user: agent, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: user.create_new_auth_token,
                                                                as: verb == :get ? nil : :json)
    response
  end

  def listed_ids
    api(:get, 'conversations', assignee_type: 'all', status: 'all')
    response.parsed_body['data']['payload'].pluck('id')
  end

  describe 'conversations: only their own' do
    it 'lists, counts, filters and finds only the ones of the person' do
      expect(listed_ids).to eq([mine.display_id])
      expect(response.parsed_body['data']['meta']).to include('all_count' => 1, 'unassigned_count' => 0)

      filter = { attribute_key: 'status', filter_operator: 'equal_to', values: ['all'], query_operator: nil }
      api(:post, 'conversations/filter', payload: [filter])
      expect(response.parsed_body['payload'].pluck('id')).to eq([mine.display_id])

      api(:get, 'search/conversations', q: 'Ana')
      expect(response.parsed_body['payload']['conversations'].pluck('id')).to eq([mine.display_id])

      api(:get, 'conversations/selection', assignee_type: 'all', status: 'all')
      expect(response.parsed_body['payload']).to include('ids' => [mine.display_id], 'count' => 1)

      api(:post, 'conversations/filter_selection', payload: [filter])
      expect(response.parsed_body['payload']).to include('ids' => [mine.display_id], 'count' => 1)
    end

    it 'opens and answers a conversation the person also answers ("Também atendem")' do
      of_colleague.conversation_co_assignees.create!(user: agent)

      expect(listed_ids).to contain_exactly(mine.display_id, of_colleague.display_id)
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:success)
      expect(api(:post, "conversations/#{of_colleague.display_id}/messages", content: 'oi [TESTE]')).to have_http_status(:success)
    end

    it 'does not find the messages of the others' do
      [mine, of_colleague].each { |conversation| create(:message, conversation: conversation, account: account, inbox: inbox, content: 'segredo') }

      api(:get, 'search/messages', q: 'segredo')

      expect(response.parsed_body['payload']['messages'].pluck('conversation_id')).to eq([mine.display_id])
    end

    it 'refuses to open, answer, assign or join the others' do
      [unassigned, of_colleague].each do |conversation|
        path = "conversations/#{conversation.display_id}"
        expect(api(:get, path)).to have_http_status(:unauthorized)
        expect(api(:get, "#{path}/messages")).to have_http_status(:unauthorized)
        expect(api(:post, "#{path}/messages", content: 'oi')).to have_http_status(:unauthorized)
        expect(api(:post, "#{path}/assignments", assignee_id: agent.id)).to have_http_status(:unauthorized)
        expect(api(:post, "#{path}/participants", user_ids: [agent.id])).to have_http_status(:unauthorized)
        expect(api(:get, "#{path}/exports")).to have_http_status(:unauthorized)
      end
      expect(api(:get, "conversations/#{mine.display_id}")).to have_http_status(:success)
    end

    it 'opens the ones they take part in, until they leave' do
      participant = of_colleague.conversation_participants.create!(user: agent)
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:success)
      expect(listed_ids).to contain_exactly(mine.display_id, of_colleague.display_id)

      expect { participant.destroy! }
        .to have_enqueued_job(ActionCableBroadcastJob)
        .with([agent.pubsub_token], 'conversation.access_revoked', { account_id: account.id, id: of_colleague.display_id })
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:unauthorized)
    end

    it 'does not hand over the old conversation of someone else, and keeps the one they start' do
      contact_inbox = of_colleague.contact_inbox
      inbox.update!(lock_to_single_conversation: true)
      custom_role.update!(permissions: permissions + ['contact_view'])

      expect(api(:post, 'conversations', source_id: contact_inbox.source_id, inbox_id: inbox.id, message: { content: 'oi' }))
        .to have_http_status(:unauthorized)
      expect(of_colleague.messages.where(content: 'oi')).to be_empty

      inbox.update!(lock_to_single_conversation: false)
      expect(api(:post, 'conversations', source_id: contact_inbox.source_id, inbox_id: inbox.id)).to have_http_status(:success)
      expect(account.conversations.last.assignee).to eq(agent)
    end

    it 'hides what a notification of the others says' do
      [mine, of_colleague].each do |conversation|
        create(:notification, account: account, user: agent, primary_actor: conversation, notification_type: 'conversation_creation')
      end

      api(:get, 'notifications')

      rows = response.parsed_body['data']['payload'].index_by { |row| row['primary_actor_id'] }
      expect(rows[mine.id]).to include('available' => true)
      expect(rows[of_colleague.id]).to include('available' => false)
      expect(rows[of_colleague.id]).not_to have_key('primary_actor')
    end

    it 'leaves the others out of the live events and of the calls' do
      expect(Conversations::Audience.tokens(of_colleague)).to include(colleague.pubsub_token)
      expect(Conversations::Audience.tokens(of_colleague)).not_to include(agent.pubsub_token)
      expect(Conversations::Audience.tokens(unassigned)).not_to include(agent.pubsub_token)
      expect(Conversations::Audience.tokens(mine)).to include(agent.pubsub_token)

      calls = [mine, of_colleague].map do |conversation|
        create(:twilio_voice_call, account: account, inbox: inbox, conversation: conversation,
                                   contact: conversation.contact, to_number: '+551130001234')
      end
      visible = Conversations::RoleScope.new(account_user.reload).apply_to_calls(TwilioVoiceCall.where(account: account))
      expect(visible).to eq([calls.first])
      calls.last.update!(agent: agent)
      expect(visible.reload).to match_array(calls)
    end
  end

  describe 'conversations: without a person and their own' do
    let(:permissions) { ['conversation_unassigned_manage'] }

    it 'opens those and refuses the ones of colleagues' do
      expect(listed_ids).to contain_exactly(mine.display_id, unassigned.display_id)
      expect(api(:get, "conversations/#{unassigned.display_id}")).to have_http_status(:success)
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:unauthorized)
    end

    it 'takes the conversation off the screen when a colleague gets it' do
      expect { unassigned.update!(assignee: colleague) }
        .to have_enqueued_job(EventDispatcherJob).at_least(:once)

      event = Events::Base.new('assignee.changed', Time.zone.now, conversation: unassigned.reload, changed_attributes: {})
      expect { ActionCableListener.instance.assignee_changed(event) }
        .to have_enqueued_job(ActionCableBroadcastJob).with([agent.pubsub_token], 'conversation.access_revoked', anything)
    end
  end

  describe 'deleting and exporting a conversation' do
    let(:permissions) { ['conversation_manage'] }

    it 'needs its own permission' do
      path = "conversations/#{unassigned.display_id}"
      expect(api(:delete, path)).to have_http_status(:unauthorized)
      expect(api(:get, "#{path}/exports")).to have_http_status(:unauthorized)

      custom_role.update!(permissions: permissions + %w[conversation_delete conversation_export])
      expect(ConversationPolicy.new({ user: agent, account: account, account_user: account_user.reload }, unassigned)).to be_export
      expect(api(:delete, path)).to have_http_status(:success)
    end
  end

  describe 'contacts: without the list' do
    let(:hidden) { of_colleague.contact }

    it 'refuses the list, the search and the filter' do
      expect(api(:get, 'contacts')).to have_http_status(:unauthorized)
      expect(api(:get, 'contacts/search', q: 'Ana')).to have_http_status(:unauthorized)
      expect(api(:post, 'contacts/filter', payload: [])).to have_http_status(:unauthorized)
      expect(api(:get, 'companies')).to have_http_status(:unauthorized)

      api(:get, 'search/contacts', q: 'Ana')
      expect(response.parsed_body['payload']['contacts']).to be_empty
    end

    it 'refuses who they do not talk to' do
      expect(api(:get, "contacts/#{hidden.id}")).to have_http_status(:unauthorized)
      expect(api(:get, "contacts/#{hidden.id}/conversations")).to have_http_status(:unauthorized)
      expect(api(:get, "contacts/#{hidden.id}/notes")).to have_http_status(:unauthorized)
      expect(api(:post, 'conversations', contact_id: hidden.id, inbox_id: inbox.id)).to have_http_status(:unauthorized)
    end

    it 'shows the contact of their conversation without letting them change it' do
      path = "contacts/#{mine.contact_id}"
      expect(api(:get, path)).to have_http_status(:success)
      expect(api(:patch, path, name: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:post, "#{path}/notes", content: 'nota')).to have_http_status(:unauthorized)
      expect(api(:post, "#{path}/labels", labels: ['vip'])).to have_http_status(:unauthorized)

      custom_role.update!(permissions: permissions + ['contact_edit'])
      expect(api(:patch, path, name: 'Outro')).to have_http_status(:success)
      expect(api(:patch, "contacts/#{hidden.id}", name: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:post, 'contacts', name: 'Novo')).to have_http_status(:unauthorized)
    end

    it 'does not send them the live changes of the contacts' do
      expect(Contacts::Audience.tokens(account)).to include(colleague.pubsub_token)
      expect(Contacts::Audience.tokens(account)).not_to include(agent.pubsub_token)

      custom_role.update!(permissions: permissions + ['contact_view'])
      expect(Contacts::Audience.tokens(account)).to eq(["account_#{account.id}"])
    end
  end

  describe 'contacts: with the list only' do
    let(:permissions) { %w[conversation_manage contact_view] }
    let(:contact) { of_colleague.contact }

    it 'reads everything and refuses to create, change or delete' do
      expect(api(:get, 'contacts')).to have_http_status(:success)
      expect(api(:get, "contacts/#{contact.id}")).to have_http_status(:success)
      expect(api(:post, 'contacts', name: 'Novo')).to have_http_status(:unauthorized)
      expect(api(:patch, "contacts/#{contact.id}", name: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:delete, "contacts/#{contact.id}")).to have_http_status(:unauthorized)
    end

    it 'refuses to import, export, merge, change many at once and create companies' do
      expect(api(:post, 'contacts/import')).to have_http_status(:unauthorized)
      expect(api(:post, 'contacts/export')).to have_http_status(:unauthorized)
      expect(api(:post, 'actions/contact_merge', base_contact_id: contact.id, mergee_contact_id: mine.contact_id)).to have_http_status(:unauthorized)
      expect(api(:post, 'bulk_actions', type: 'Contact', ids: [contact.id], labels: { add: ['vip'] })).to have_http_status(:unauthorized)
      expect(api(:post, 'companies', company: { name: 'Nova' })).to have_http_status(:unauthorized)
    end

    it 'reads the leads and refuses to change their situation or temperature' do
      mark = create(:crm_lead_mark, account: account, contact: contact)
      path = "contacts/#{contact.id}/crm_lead"
      expect(api(:get, 'contacts', leads: true)).to have_http_status(:success)
      expect(response.parsed_body.dig('meta', 'lead_counts')).to include('open' => 1)
      expect(api(:get, path)).to have_http_status(:success)
      expect(api(:patch, path, status: 'contacted')).to have_http_status(:unauthorized)

      api(:post, 'bulk_operations/selection', type: 'Contact', ids: [contact.id])
      expect(api(:post, 'bulk_operations', selection_id: response.parsed_body['id'], action_name: 'set_lead_temperature', value: 'hot'))
        .to have_http_status(:unauthorized)
      expect(mark.reload).to have_attributes(status: 'new', temperature: nil)

      custom_role.update!(permissions: permissions + ['contact_edit'])
      expect(api(:patch, path, status: 'contacted')).to have_http_status(:success)
    end

    it 'allows each one with its permission' do
      custom_role.update!(permissions: permissions + %w[contact_edit contact_delete contact_export])

      expect(api(:post, 'contacts', name: 'Novo')).to have_http_status(:success)
      expect(api(:post, 'contacts/export')).to have_http_status(:success)
      expect(api(:delete, "contacts/#{contact.id}")).to have_http_status(:success)
    end
  end

  describe 'CRM funnels' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
    let!(:task) { create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: mine) }
    let(:tasks_path) { "crm/funnels/#{funnel.id}/tasks" }

    before { create(:crm_funnel_member, funnel: funnel, user: agent) }

    it 'refuses everything without the CRM' do
      expect(api(:get, 'crm/funnels').parsed_body.to_s).not_to include(funnel.name)
      expect(api(:get, "crm/funnels/#{funnel.id}")).to have_http_status(:not_found)
      expect(api(:get, tasks_path)).to have_http_status(:not_found)
      expect(api(:get, "#{tasks_path}/#{task.id}")).to have_http_status(:not_found)
      expect(api(:get, 'crm/goals')).to have_http_status(:unauthorized)
      expect(api(:get, "conversations/#{mine.display_id}/crm_tasks").parsed_body.to_s).not_to include(task.title)
    end

    it 'only shows the cards to who cannot change them' do
      custom_role.update!(permissions: permissions + %w[crm_view])

      expect(api(:get, "#{tasks_path}/#{task.id}")).to have_http_status(:success)
      expect(api(:post, tasks_path, title: 'Novo', stage_id: funnel.stages.first.id)).to have_http_status(:unauthorized)
      expect(api(:patch, "#{tasks_path}/#{task.id}", title: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:post, "#{tasks_path}/#{task.id}/move", stage_id: funnel.stages.second.id)).to have_http_status(:unauthorized)
      expect(api(:delete, "#{tasks_path}/#{task.id}")).to have_http_status(:unauthorized)
      new_card = { funnel_id: funnel.id, stage_id: funnel.stages.first.id }
      expect(api(:post, "conversations/#{mine.display_id}/crm_tasks", **new_card)).to have_http_status(:unauthorized)
    end

    it 'allows each action with its permission' do
      custom_role.update!(permissions: permissions + %w[crm_view crm_edit])
      expect(api(:patch, "#{tasks_path}/#{task.id}", title: 'Outro')).to have_http_status(:success)
      expect(api(:delete, "#{tasks_path}/#{task.id}")).to have_http_status(:unauthorized)

      custom_role.update!(permissions: permissions + %w[crm_view crm_delete])
      expect(api(:delete, "#{tasks_path}/#{task.id}")).to have_http_status(:success)
    end

    it 'opens the funnels of the others only with every funnel, and never their settings' do
      other_funnel = create(:crm_funnel, account: account)
      custom_role.update!(permissions: permissions + %w[crm_view])
      expect(api(:get, "crm/funnels/#{other_funnel.id}")).to have_http_status(:not_found)

      custom_role.update!(permissions: permissions + %w[crm_view crm_all_funnels])
      expect(api(:get, "crm/funnels/#{other_funnel.id}")).to have_http_status(:success)
      expect(api(:patch, "crm/funnels/#{other_funnel.id}", name: 'Outro')).to have_http_status(:unauthorized)
    end
  end

  describe 'Atendimento' do
    it 'refuses the page, its actions and the waiting count of the sidebar' do
      expect(api(:get, 'crm/attendance')).to have_http_status(:unauthorized)
      expect(api(:post, "crm/attendance/#{mine.display_id}/take")).to have_http_status(:unauthorized)
      expect(api(:get, "crm/attendance/#{mine.display_id}/targets")).to have_http_status(:unauthorized)
      expect(api(:get, 'crm_radar')).to have_http_status(:unauthorized)
    end

    it 'opens with the permission' do
      custom_role.update!(permissions: permissions + %w[attendance_view])

      expect(api(:get, 'crm/attendance')).to have_http_status(:success)
      expect(api(:get, 'crm_radar')).to have_http_status(:success)
    end
  end

  describe 'Webmail' do
    let(:permissions) { ['conversation_manage'] }
    let(:email_inbox) { create(:channel_email, account: account).inbox }
    let!(:email) do
      [agent, colleague].each { |user| create(:inbox_member, inbox: email_inbox, user: user) }
      create(:conversation, account: account, inbox: email_inbox, assignee: agent)
    end

    it 'refuses the mailbox and its conversations, also the ones assigned to them' do
      expect(api(:get, 'webmail/accounts')).to have_http_status(:unauthorized)
      expect(api(:get, 'webmail/threads')).to have_http_status(:unauthorized)
      expect(api(:get, "conversations/#{email.display_id}")).to have_http_status(:unauthorized)
      expect(api(:post, "conversations/#{email.display_id}/messages", content: 'oi')).to have_http_status(:unauthorized)
      expect(api(:post, 'conversations', source_id: email.contact_inbox.source_id, inbox_id: email_inbox.id)).to have_http_status(:unauthorized)
      expect(listed_ids).to contain_exactly(mine.display_id, unassigned.display_id, of_colleague.display_id)
    end

    it 'leaves them out of the live events, of the unread count and of who receives emails' do
      expect(Conversations::Audience.tokens(email)).to include(colleague.pubsub_token)
      expect(Conversations::Audience.tokens(email)).not_to include(agent.pubsub_token)
      expect(email_inbox.assignable_agents).to eq([colleague])
      expect(email_inbox.member_ids_with_assignment_capacity).to eq([colleague.id])

      email.update!(status: :open, agent_last_seen_at: 1.day.ago)
      create(:message, account: account, inbox: email_inbox, conversation: email, message_type: :incoming)
      counts = ->(user) { Conversations::UnreadCounts::Counter.new(account: account, user: user).perform[:inboxes] }
      expect(counts.call(colleague)).to have_key(email_inbox.id.to_s)
      expect(counts.call(agent)).not_to have_key(email_inbox.id.to_s)
    end

    it 'does not offer the email inbox to start a conversation' do
      contact = create(:contact, account: account, email: 'ana@example.com')
      path = "contacts/#{contact.id}/contactable_inboxes"
      custom_role.update!(permissions: permissions + ['contact_view'])
      expect(api(:get, path).parsed_body.to_s).not_to include('ana@example.com')

      custom_role.update!(permissions: permissions + %w[contact_view webmail_view])
      expect(api(:get, path).parsed_body.to_s).to include('ana@example.com')
    end

    it 'opens with the permission, still by the conversation level' do
      custom_role.update!(permissions: %w[conversation_participating_manage webmail_view])
      other = create(:conversation, account: account, inbox: email_inbox, assignee: colleague)

      expect(api(:get, 'webmail/accounts')).to have_http_status(:success)
      expect(api(:get, "conversations/#{email.display_id}")).to have_http_status(:success)
      expect(api(:get, "conversations/#{other.display_id}")).to have_http_status(:unauthorized)
    end
  end

  describe 'calls' do
    include_context 'with Twilio voice encryption'

    let(:voice_inbox) { create(:channel_twilio_voice, account: account).inbox }
    let(:path) { "conversations/#{mine.display_id}" }
    let(:recordings) do
      phone = create(:twilio_voice_call, account: account, inbox: voice_inbox, conversation: mine, contact: mine.contact, agent: agent)
      whatsapp = WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: mine.contact, conversation: mine,
                                           provider_call_id: 'call-1', status: 'completed')
      ["twilio_voice_calls/#{phone.id}/recording", "whatsapp_voice_calls/#{whatsapp.id}/recording", "whatsapp_voice_calls/#{whatsapp.id}/transcript"]
    end

    before do
      create(:inbox_member, inbox: voice_inbox, user: agent)
      allow(AccountModules).to receive(:enabled?).and_return(true)
    end

    it 'refuses the page, to call and to hear the recordings' do
      expect(api(:get, 'call_logs')).to have_http_status(:unauthorized)
      recordings.each { |recording| expect(api(:get, recording)).to have_http_status(:unauthorized) }
      expect(Notification::InboxSummaryCards.new(agent, account, 'UTC').perform[:missed_calls]).to be_nil
    end

    it 'refuses every way to start a call and still answers the received ones' do
      expect(api(:get, 'twilio_voice_calls/origins')).to have_http_status(:unauthorized)
      expect(api(:post, 'twilio_voice_calls', inbox_id: voice_inbox.id, to: '+5511999990000')).to have_http_status(:unauthorized)
      expect(api(:post, 'whatsapp_voice_calls', conversation_id: mine.display_id, sdp_offer: 'x')).to have_http_status(:unauthorized)
      expect(api(:post, 'whatsapp_voice_calls/request_permission', conversation_id: mine.display_id)).to have_http_status(:unauthorized)
      expect(api(:post, "#{path}/video_call")).to have_http_status(:unauthorized)
      expect(api(:get, "#{path}/video_call")).to have_http_status(:success)
      expect(api(:get, 'twilio_voice_calls', ringing: 1)).to have_http_status(:success)
    end

    it 'allows each one with its permission' do
      custom_role.update!(permissions: permissions + %w[call_view call_make call_recording])

      expect(api(:get, 'call_logs')).to have_http_status(:success)
      expect(api(:get, 'twilio_voice_calls/origins')).to have_http_status(:success)
      expect(api(:post, "#{path}/video_call")).to have_http_status(:success)
      expect(recordings.map { |recording| api(:get, recording).status }).to all(eq(404))
    end
  end

  describe 'reports' do
    let(:period) { { type: 'account', since: 1.week.ago.to_i.to_s, until: Time.current.to_i.to_s } }
    let(:paths) do
      %w[v2/reports/summary v2/summary_reports/agent v2/live_reports/conversation_metrics v2/sales_report v2/ai_report
         v2/email_report v2/call_report v1/csat_survey_responses v1/csat_survey_responses/metrics]
    end

    def statuses
      headers = agent.create_new_auth_token
      paths.map do |path|
        get "/api/#{path.sub('/', "/accounts/#{account.id}/")}", params: period, headers: headers
        response.status
      end
    end

    it 'refuses the reports and the satisfaction answers' do
      expect(statuses).to all(eq(401))
    end

    it 'opens them with the permission' do
      custom_role.update!(permissions: permissions + %w[report_manage])

      expect(statuses).to all(eq(200))
    end
  end

  it 'keeps the access of who has no custom role' do
    account_user.update!(custom_role: nil)

    expect(listed_ids).to contain_exactly(mine.display_id, unassigned.display_id, of_colleague.display_id)
    expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:success)
    expect(api(:get, 'contacts')).to have_http_status(:success)
    expect(api(:patch, "contacts/#{of_colleague.contact_id}", name: 'Outro')).to have_http_status(:success)
    expect(api(:delete, "conversations/#{mine.display_id}")).to have_http_status(:unauthorized)
    expect(api(:delete, "contacts/#{mine.contact_id}")).to have_http_status(:unauthorized)
    expect(api(:post, 'contacts/export')).to have_http_status(:unauthorized)
  end
end
