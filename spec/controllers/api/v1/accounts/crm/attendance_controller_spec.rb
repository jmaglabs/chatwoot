require 'rails_helper'

RSpec.describe 'CRM attendance API', type: :request do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:ai_inbox) { create(:inbox, account: account) }
  let(:people_inbox) { create(:inbox, account: account) }
  let!(:ai_agent) do
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: ai_inbox) }
  end
  let(:path) { "/api/v1/accounts/#{account.id}/crm/attendance" }

  include_context 'with CRM AI account key encryption'

  before do
    # The AI answers only with AI on and the account's own provider key.
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    [ai_inbox, people_inbox].each do |inbox|
      create(:inbox_member, inbox: inbox, user: member)
      create(:inbox_member, inbox: inbox, user: colleague)
    end
  end

  # Chatwoot's auto-assignment (online people with capacity) picks this person.
  def auto_assign_to(user)
    service = instance_double(AutoAssignment::AgentAssignmentService, find_assignee: user)
    allow(AutoAssignment::AgentAssignmentService).to receive(:new).and_return(service)
  end

  def conversation_in(inbox, **attrs)
    create(:conversation, account: account, inbox: inbox, assignee: nil, status: :open, **attrs)
  end

  describe 'GET index' do
    let!(:waiting) { conversation_in(people_inbox, waiting_since: 2.hours.ago) }
    let!(:handed_off) do
      conversation_in(ai_inbox, waiting_since: 3.hours.ago).tap do |conversation|
        create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent, reason: 'customer_asked')
      end
    end
    let!(:with_ai) { conversation_in(ai_inbox) }
    let!(:with_bot) { conversation_in(people_inbox, status: :pending) }
    let!(:mine) { conversation_in(people_inbox, assignee: member) }

    before do
      conversation_in(people_inbox, assignee: colleague)
      conversation_in(people_inbox, status: :resolved)
      create(:conversation, account: create(:account))
    end

    it 'splits the active conversations into queue, automatic and mine' do
      create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :incoming, content: 'Primeira')
      create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :incoming, content: 'Quero   um orçamento')
      create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :outgoing, content: 'Resposta')

      get path, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['meta']).to include('tab' => 'queue', 'counts' => { 'queue' => 2, 'automatic' => 2, 'mine' => 1, 'team' => 2, 'pending' => 0 })
      expect(body['payload'].pluck('id')).to eq([handed_off.display_id, waiting.display_id])
      expect(body['payload'].first['ai_paused_reason']).to eq('customer_asked')
      expect(body['payload'].last).to include('preview' => 'Quero um orçamento', 'ai_paused_reason' => nil)

      get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(with_ai.display_id, with_bot.display_id)

      get path, params: { tab: 'mine' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([mine.display_id])
    end

    it 'keeps WhatsApp groups out of every tab and count', :aggregate_failures do
      group = conversation_in(people_inbox, waiting_since: 4.hours.ago, group_chat: true)
      ai_group = conversation_in(ai_inbox, group_chat: true)

      get path, headers: member.create_new_auth_token

      body = response.parsed_body
      expect(body['meta']['counts']).to eq('queue' => 2, 'automatic' => 2, 'mine' => 1, 'team' => 2, 'pending' => 0)
      expect(body['payload'].pluck('id')).not_to include(group.display_id, ai_group.display_id)
      get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).not_to include(ai_group.display_id)
      get path, params: { conversation_id: group.display_id }, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload']).to be_empty
    end

    context 'with an email inbox' do
      # Every kind of email that used to show: waiting, with a bot, with a person,
      # with the AI alerts and with a result of the analysis.
      def create_emails
        email_inbox = create(:channel_email, account: account).inbox
        create(:inbox_member, inbox: email_inbox, user: member)
        [{ waiting_since: 5.hours.ago }, { status: :pending }, { assignee: member }, { assignee: colleague }].map do |attrs|
          conversation_in(email_inbox, **attrs).tap { |mail| add_ai_work(mail) }
        end
      end

      def add_ai_work(conversation)
        create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent, reason: 'customer_asked')
        SupportCase.create!(conversation: conversation, title: '[TESTE] Caso', details: 'Detalhe')
        CrmAiConversationAnalysis.create!(account: account, conversation: conversation, situation: 'needs_reply', reason: 'Motivo',
                                          next_step: 'Responder', analyzed_at: Time.current)
      end

      def shown(user, params = {})
        get path, params: params, headers: user.create_new_auth_token
        response.parsed_body
      end

      it 'keeps the emails out of every tab, count, filter and search', :aggregate_failures do
        mails = create_emails
        lists = %w[queue automatic team mine pending].map { |tab| { tab: tab } } + %w[handoff case waiting].map { |type| { type: type } }
        lists += mails.flat_map { |mail| [{ q: mail.contact.name }, { conversation_id: mail.display_id }] }

        [admin, member].each do |user|
          meta = shown(user)['meta']
          expect(meta['counts']).to include('queue' => 2, 'automatic' => 2, 'team' => 2, 'pending' => 0)
          expect(meta['type_counts']).to eq('handoff' => 1, 'case' => 0, 'waiting' => 1)
          expect(shown(user, tab: 'team')['meta']['team']['inboxes'].pluck('id')).to eq([people_inbox.id])

          lists.each do |params|
            expect(shown(user, params)['payload'].pluck('id') & mails.map(&:display_id)).to be_empty, params.to_s
          end
        end
      end

      it 'opens an empty page for an old link, and leaves the emails as they were', :aggregate_failures do
        mails = create_emails
        before = mails.map { |mail| mail.reload.status }
        body = shown(admin, conversation_id: mails.first.display_id)

        expect(response).to have_http_status(:ok)
        expect(body['payload']).to be_empty
        expect(Conversations::ChannelRule.email(account.conversations, account)).to match_array(mails)
        expect(mails.map { |mail| mail.reload.status }).to eq(before)
      end

      it 'keeps the other channels with an AI alert' do
        stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
        page = create(:channel_facebook_page, account: account, inbox: create(:inbox, account: account))
        whatsapp = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
        alerted = [create(:channel_instagram, account: account), page, whatsapp].map do |channel|
          conversation_in(channel.inbox).tap { |item| SupportCase.create!(conversation: item, title: '[TESTE] Caso', details: 'Detalhe') }
        end

        expect(shown(admin, type: 'case')['payload'].pluck('id')).to match_array(alerted.map(&:display_id))
      end
    end

    it 'leaves an open conversation in the queue when an external bot holds the inbox' do
      opened = conversation_in(ai_inbox).tap { |conversation| conversation.update!(status: :open) }
      get path, params: { tab: 'automatic' }, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(opened.display_id)

      # Links made before the exclusive mode: the external bot wins, and it
      # only handles pending conversations.
      build(:agent_bot_inbox, inbox: ai_inbox, agent_bot: create(:agent_bot, account: account)).save!(validate: false)
      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to include(opened.display_id)
      expect(response.parsed_body['payload'].pluck('id')).not_to include(with_ai.display_id)
    end

    it 'sends the AI inbox conversations to the queue while the AI cannot answer' do
      CrmAiProviderKey.find_by(account: account).destroy!
      pending_ai = conversation_in(ai_inbox, status: :pending)

      get path, headers: member.create_new_auth_token

      body = response.parsed_body
      expect(body['meta']['counts']).to eq('queue' => 4, 'automatic' => 1, 'mine' => 1, 'team' => 2, 'pending' => 0)
      expect(body['payload'].pluck('id')).to include(with_ai.display_id, pending_ai.display_id)
      get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([with_bot.display_id])
    end

    it 'checks the key by the agent that answers first in each inbox' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      other_inbox = create(:inbox, account: account)
      create(:crm_ai_agent, account: account, provider: 'anthropic', model: 'claude-haiku-4-5').crm_ai_agent_inboxes.create!(inbox: other_inbox)
      still_ai = conversation_in(other_inbox)
      CrmAiProviderKey.for(account, 'openai').destroy!

      get path, params: { tab: 'automatic' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(with_bot.display_id, still_ai.display_id)
      get path, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(with_ai.display_id)
    end

    it 'leaves to people what an agent turned off would answer, even with its key saved' do
      jobs = [Crm::AiAgents::TurnedOffJob, Inboxes::ReleaseBotConversationsJob]
      perform_enqueued_jobs(only: jobs) { ai_agent.update!(enabled: false) }

      get path, params: { tab: 'automatic' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(with_bot.display_id)
    end

    it 'sends to the queue a contact with the AI blocked, with a mark on the card', :aggregate_failures do
      blocked = conversation_in(ai_inbox)
      CrmContactAiBlock.block!(blocked.contact)

      get path, headers: member.create_new_auth_token

      body = response.parsed_body
      expect(body['meta']['counts']).to include('queue' => 3, 'automatic' => 2)
      expect(body['payload'].find { |item| item['id'] == blocked.display_id }).to include('contact_ai_blocked' => true)
      expect(body['payload'].find { |item| item['id'] == waiting.display_id }).to include('contact_ai_blocked' => false)
      expect(CrmAiHandoff.exists?(conversation: blocked)).to be(false)

      get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).not_to include(blocked.display_id)
    end

    it 'shows the seller who owns each contact' do
      create(:crm_contact_owner, account: account, contact: waiting.contact, user: colleague)
      create(:crm_contact_owner, account: account, contact: handed_off.contact, user: outsider)
      AccountUser.find_by(account: account, user: outsider).destroy!

      get path, headers: member.create_new_auth_token

      rows = response.parsed_body['payload'].index_by { |row| row['id'] }
      expect(rows[waiting.display_id]).to include('contact_owner_id' => colleague.id, 'contact_owner_name' => colleague.name,
                                                  'contact_owned_by_me' => false)
      expect(rows[handed_off.display_id]).to include('contact_owner_id' => nil, 'contact_owner_name' => nil, 'contact_owned_by_me' => false)

      get path, headers: colleague.create_new_auth_token
      expect(response.parsed_body['payload'].find { |row| row['id'] == waiting.display_id }['contact_owned_by_me']).to be(true)
    end

    # rubocop:disable RSpec/MultipleMemoizedHelpers
    describe 'Com a equipe' do
      # Chatwoot drops an assignee who is not of the conversation's team.
      let(:sales) { create(:team, account: account, name: 'Vendas').tap { |team| create(:team_member, team: team, user: colleague) } }
      let!(:colleague_chat) { conversation_in(ai_inbox, assignee: colleague, team: sales, waiting_since: 30.minutes.ago) }

      it 'lists every assigned conversation, with who has how many and the filters' do
        get path, params: { tab: 'team' }, headers: admin.create_new_auth_token

        body = response.parsed_body
        assigned_ids = Conversation.where(account: account, status: %i[open pending]).where.not(assignee_id: nil).map(&:display_id)
        expect(body['payload'].pluck('id')).to match_array(assigned_ids)
        expect(body['meta']['counts']['team']).to eq(assigned_ids.size)
        expect(body['meta']['team']['agents'].pluck('name', 'count')).to eq([[colleague.name, 2], [member.name, 1]])
        expect(body['meta']['team']['teams']).to eq([{ 'id' => sales.id, 'name' => 'vendas' }])
        expect(body['meta']['team']['inboxes'].pluck('id')).to contain_exactly(ai_inbox.id, people_inbox.id)
      end

      it 'filters by person, team and inbox' do
        get path, params: { tab: 'team', assignee_id: colleague.id }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('assignee_id').uniq).to eq([colleague.id])

        get path, params: { tab: 'team', team_id: sales.id }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to eq([colleague_chat.display_id])
        # The summary keeps every person of the other filters.
        expect(response.parsed_body['meta']['team']['agents'].pluck('id')).to eq([colleague.id])

        get path, params: { tab: 'team', inbox_id: ai_inbox.id, assignee_id: member.id }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload']).to be_empty

        # The other tabs ignore them.
        get path, params: { tab: 'mine', team_id: sales.id }, headers: member.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to eq([mine.display_id])
      end

      it 'counts a conversation for each person who also answers it ("Também atendem")' do
        colleague_chat.conversation_co_assignees.create!(user: member)

        get path, params: { tab: 'team' }, headers: admin.create_new_auth_token
        expect(response.parsed_body['meta']['team']['agents'].pluck('name', 'count')).to contain_exactly([colleague.name, 2], [member.name, 2])
        card = response.parsed_body['payload'].find { |item| item['id'] == colleague_chat.display_id }
        expect(card['co_assignees'].pluck('id')).to eq([member.id])

        get path, params: { tab: 'team', assignee_id: member.id }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to include(colleague_chat.display_id)

        get path, params: { tab: 'mine' }, headers: member.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to include(colleague_chat.display_id)
      end

      # A person answered a conversation of a contact with the AI blocked without
      # taking it: nobody is assigned, the handoff says who has it ("Responsável")
      # and the customer wrote again, so it waits in the queue too.
      def taken_without_assignee
        conversation_in(ai_inbox).tap do |taken|
          create(:crm_contact_ai_block, account: account, contact: taken.contact)
          create(:message, conversation: taken, account: account, inbox: ai_inbox, message_type: :incoming, content: 'Oi')
          travel(1.minute)
          create(:message, conversation: taken, account: account, inbox: ai_inbox, message_type: :outgoing, sender: colleague, content: 'Olá')
          travel(1.minute)
          create(:message, conversation: taken, account: account, inbox: ai_inbox, message_type: :incoming, content: 'E aí?')
        end
      end

      it 'lists a conversation a person took through an AI alert without being assigned' do
        taken = taken_without_assignee
        expect(CrmAiHandoff.find_by(conversation: taken)).to have_attributes(reason: 'manual', status: 'acknowledged', acknowledged_by: colleague)

        get path, params: { tab: 'team' }, headers: admin.create_new_auth_token

        body = response.parsed_body
        expect(body['payload'].find { |item| item['id'] == taken.display_id })
          .to include('assignee_id' => nil, 'taken_by_id' => colleague.id, 'taken_by_name' => colleague.name,
                      'handoff' => include('reason' => 'manual', 'acknowledged_by_name' => colleague.name))
        expect(body['meta']['counts']['team']).to eq(body['payload'].size)
        expect(body['meta']['team']['agents'].pluck('name', 'count')).to eq([[colleague.name, 3], [member.name, 1]])

        get path, params: { tab: 'team', assignee_id: colleague.id }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to include(taken.display_id)
        get path, params: { tab: 'team', assignee_id: member.id }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).not_to include(taken.display_id)
      end

      it 'keeps it in the queue and in Minhas of whoever took it, until it goes back to the AI' do
        taken = taken_without_assignee

        get path, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].find { |item| item['id'] == taken.display_id }).to include('taken_by_name' => colleague.name)
        get path, params: { tab: 'mine' }, headers: colleague.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to include(taken.display_id)

        CrmAiHandoff.find_by(conversation: taken).release!
        get path, params: { tab: 'team' }, headers: admin.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).not_to include(taken.display_id)
      end

      it 'shows agents only the conversations their inboxes and role allow' do
        get path, params: { tab: 'team' }, headers: outsider.create_new_auth_token

        expect(response.parsed_body['payload']).to be_empty
        expect(response.parsed_body['meta']['team']).to eq('agents' => [], 'teams' => [], 'inboxes' => [])
      end

      it 'tells who gave the conversation, since when, and the last message of each side' do
        # The notes are in the account language; the English ones still count.
        account.update!(locale: 'pt_BR')
        travel_to(1.hour.ago) do
          create(:message, conversation: colleague_chat, account: account, inbox: ai_inbox, message_type: :activity,
                           content: "Atribuído a #{colleague.name} por #{admin.name}")
        end
        create(:message, conversation: colleague_chat, account: account, inbox: ai_inbox, message_type: :activity,
                         content: "Atribuído a #{member.name} por #{admin.name}")
        create(:message, conversation: colleague_chat, account: account, inbox: ai_inbox, message_type: :outgoing, sender: colleague,
                         content: 'Já vejo isso')
        create(:message, conversation: colleague_chat, account: account, inbox: ai_inbox, message_type: :outgoing, sender: colleague,
                         content: 'Nota interna', private: true)
        create(:message, conversation: colleague_chat, account: account, inbox: ai_inbox, message_type: :incoming, content: 'Obrigado')
        create(:message, conversation: mine, account: account, inbox: people_inbox, message_type: :activity,
                         content: "#{member.name} self-assigned this conversation")

        get path, params: { tab: 'team' }, headers: admin.create_new_auth_token

        rows = response.parsed_body['payload'].index_by { |row| row['id'] }
        chat = rows[colleague_chat.display_id]
        expect(chat).to include('assignee_name' => colleague.name, 'team_name' => 'vendas', 'assigned_by_name' => admin.name)
        expect(Time.zone.parse(chat['assigned_at'])).to be_within(2.minutes).of(1.hour.ago)
        expect(chat['last_agent_message']).to include('content' => 'Já vejo isso', 'sender_name' => colleague.name)
        expect(chat['last_customer_message']).to include('content' => 'Obrigado')
        expect(rows[mine.display_id]).to include('assigned_by_name' => member.name)
        expect(rows.values.find { |row| row['assignee_id'] == colleague.id && row['id'] != colleague_chat.display_id })
          .to include('assigned_at' => nil, 'assigned_by_name' => nil, 'last_agent_message' => nil)
      end
    end
    # rubocop:enable RSpec/MultipleMemoizedHelpers

    it 'shows agents only the inboxes they belong to' do
      get path, headers: outsider.create_new_auth_token

      expect(response.parsed_body['meta']['counts']).to eq('queue' => 0, 'automatic' => 0, 'mine' => 0, 'team' => 0, 'pending' => 0)
      expect(response.parsed_body['payload']).to be_empty
    end

    it 'pages the list' do
      create_list(:conversation, 25, account: account, inbox: people_inbox, assignee: nil, status: :open)

      get path, params: { page: 2 }, headers: admin.create_new_auth_token

      expect(response.parsed_body['meta']).to include('page' => 2, 'per_page' => 25)
      expect(response.parsed_body['payload'].size).to eq(2)
    end

    describe 'with the AI alerts on the cards' do
      def ai_case(conversation, **attrs)
        SupportCase.create!(conversation: conversation, title: 'Confirmar horário de sábado', details: 'Cliente perguntou', **attrs)
      end

      # A case of a conversation the AI still answers, a handoff of one someone
      # has, and a case of a conversation already passed to the team.
      def open_alerts
        alerts = { case_open: ai_case(with_ai, pending_question: 'Vocês abrem sábado?'),
                   assigned: conversation_in(people_inbox, assignee: colleague), second_case: ai_case(handed_off) }
        create(:crm_ai_handoff, account: account, conversation: alerts[:assigned], crm_ai_agent: ai_agent, reason: 'requested_by_ai',
                                pending_question: 'Qual o prazo de entrega?')
        alerts
      end

      it 'brings every alert nobody took to the queue, each conversation once' do
        assigned = open_alerts[:assigned]

        get path, headers: member.create_new_auth_token

        body = response.parsed_body
        ids = body['payload'].pluck('id')
        expect(ids).to contain_exactly(handed_off.display_id, waiting.display_id, with_ai.display_id, assigned.display_id)
        expect(ids.uniq.size).to eq(ids.size)
        expect(body['meta']['counts']).to eq('queue' => 4, 'automatic' => 1, 'mine' => 1, 'team' => 3, 'pending' => 0)

        get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to eq([with_bot.display_id])
      end

      it 'puts the alerts of a conversation on its card' do
        alerts = open_alerts

        get path, headers: member.create_new_auth_token

        rows = response.parsed_body['payload'].index_by { |row| row['id'] }
        expect(rows[with_ai.display_id]['handoff']).to be_nil
        expect(rows[with_ai.display_id]['cases'].first).to include('id' => alerts[:case_open].id, 'status' => 'open',
                                                                   'pending_question' => 'Vocês abrem sábado?', 'pilot_origin' => false)
        expect(rows[alerts[:assigned].display_id]['handoff']).to include('reason' => 'requested_by_ai', 'status' => 'open',
                                                                         'pending_question' => 'Qual o prazo de entrega?',
                                                                         'needs_guidance' => true, 'agent_name' => ai_agent.name)
        expect(rows[handed_off.display_id]['handoff']).to include('reason' => 'customer_asked')
        expect(rows[handed_off.display_id]['cases'].pluck('id')).to eq([alerts[:second_case].id])
        expect(rows[waiting.display_id]).to include('handoff' => nil, 'cases' => [])
      end

      it 'moves an alert the person took to Minhas, even of a closed conversation' do
        closed = conversation_in(people_inbox, status: :resolved)
        ai_case(closed).acknowledge!(member)
        CrmAiHandoff.find_by(conversation: handed_off).acknowledge!(member)
        ai_case(with_ai).acknowledge!(colleague)

        get path, params: { tab: 'mine' }, headers: member.create_new_auth_token

        body = response.parsed_body
        expect(body['payload'].pluck('id')).to contain_exactly(mine.display_id, closed.display_id, handed_off.display_id)
        expect(body['meta']['counts']['mine']).to eq(3)
        row = body['payload'].find { |item| item['id'] == handed_off.display_id }
        expect(row['handoff']).to include('status' => 'acknowledged', 'acknowledged_by_name' => member.name)

        # A case another person took leaves the queue and goes back to the AI tab.
        get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to include(with_ai.display_id)
      end

      # The AI asked for help in a conversation that waits less than a full page
      # of older ones: it used to be on page 2, out of sight.
      it 'lists the alerts nobody took first, ahead of a full page of older conversations', :aggregate_failures do
        create_list(:conversation, 25, account: account, inbox: people_inbox, assignee: nil, status: :open, waiting_since: 2.days.ago)
        quiet = conversation_in(ai_inbox, waiting_since: 1.minute.ago)
        create(:crm_ai_handoff, account: account, conversation: quiet, crm_ai_agent: ai_agent, reason: 'requested_by_ai',
                                pending_question: '[TESTE] Poderiam mandar a fatura do mês?')
        with_case = conversation_in(people_inbox, waiting_since: 5.minutes.ago).tap { |conversation| ai_case(conversation) }

        get path, headers: admin.create_new_auth_token

        body = response.parsed_body
        expect(body['payload'].size).to eq(25)
        expect(body['payload'].first(3).pluck('id')).to contain_exactly(handed_off.display_id, with_case.display_id, quiet.display_id)
        expect(body['payload'].first(3)).to all(satisfy { |row| row['handoff'].present? || row['cases'].present? })
        expect(body['payload'].fourth['handoff']).to be_nil
        expect(body['meta']['type_counts']).to eq('handoff' => 2, 'case' => 1, 'waiting' => 26)
        expect(body['meta']['counts']['queue']).to eq(29)

        get path, params: { tab: 'mine' }, headers: admin.create_new_auth_token
        expect(response.parsed_body['meta']).not_to have_key('type_counts')
      end

      it 'shows one kind of the queue at a time' do
        ai_case(with_ai)

        {
          'handoff' => [handed_off.display_id],
          'case' => [with_ai.display_id],
          'waiting' => [waiting.display_id]
        }.each do |type, expected|
          get path, params: { type: type }, headers: member.create_new_auth_token
          expect(response.parsed_body['payload'].pluck('id')).to eq(expected), type
          expect(response.parsed_body['meta']['type']).to eq(type)
        end

        get path, params: { type: 'budget' }, headers: member.create_new_auth_token
        expect(response.parsed_body['meta']['type']).to be_nil
        expect(response.parsed_body['payload'].size).to eq(3)
      end

      context 'with a phone inbox' do
        include_context 'with Twilio voice encryption'

        it 'shows the conversation of a call only while it has an AI alert' do
          phone_inbox = create(:channel_twilio_voice, account: account).inbox
          create(:inbox_member, inbox: phone_inbox, user: member)
          conversation_in(phone_inbox)
          conversation_in(phone_inbox, status: :pending)
          conversation_in(phone_inbox, assignee: member)
          with_case = conversation_in(phone_inbox).tap { |conversation| ai_case(conversation) }
          passed_on = conversation_in(phone_inbox)
          handoff = create(:crm_ai_handoff, account: account, conversation: passed_on, crm_ai_agent: ai_agent, reason: 'customer_asked')

          ids = lambda do |tab|
            get path, params: { tab: tab }, headers: member.create_new_auth_token
            response.parsed_body['payload'].pluck('id')
          end

          expect(ids.call('queue')).to contain_exactly(waiting.display_id, handed_off.display_id, with_case.display_id, passed_on.display_id)
          expect(ids.call('automatic')).to contain_exactly(with_ai.display_id, with_bot.display_id)
          expect(ids.call('mine')).to eq([mine.display_id])

          handoff.acknowledge!(member)
          expect(ids.call('mine')).to contain_exactly(mine.display_id, passed_on.display_id)
        end
      end

      it 'opens one conversation alone, whatever its tab, only when the person can see it' do
        ai_case(with_ai)

        get path, params: { conversation_id: with_ai.display_id, tab: 'mine' }, headers: member.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('id')).to eq([with_ai.display_id])
        expect(response.parsed_body['payload'].first['cases'].size).to eq(1)

        get path, params: { conversation_id: with_ai.display_id }, headers: outsider.create_new_auth_token
        expect(response.parsed_body['payload']).to be_empty
      end

      it 'leaves the alerts out when their module is off' do
        ai_case(with_ai)
        account.disable_features!('support_cases')

        get path, headers: member.create_new_auth_token

        body = response.parsed_body
        expect(body['payload'].pluck('id')).not_to include(with_ai.display_id)
        expect(body['payload'].pluck('cases')).to all(be_empty)
        expect(body['payload'].find { |row| row['id'] == handed_off.display_id }['handoff']).to be_present

        account.disable_features!('ai_agents')
        get path, headers: member.create_new_auth_token
        expect(response.parsed_body['payload'].pluck('handoff')).to all(be_nil)
      end
    end

    describe 'with conversations someone already answered' do
      # The AI answered, then a person wrote: the AI is quiet and nobody is assigned.
      def answered_by_member
        conversation_in(ai_inbox).tap do |conversation|
          says(conversation, :incoming)
          travel(1.minute)
          says(conversation, :outgoing, sender: member)
        end
      end

      def says(conversation, type, **attrs)
        create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: type, **attrs)
      end

      # The list, always checked against its own counter.
      def ids(tab = 'queue', user: member, **params)
        get path, params: { tab: tab, **params }, headers: user.create_new_auth_token
        body = response.parsed_body
        expect(body['meta']['counts'][tab]).to eq(body['payload'].size) if params.empty?
        body['payload'].pluck('id')
      end

      it 'leaves the queue when the last word is ours, for agents and administrators, and stays with who answered' do
        answered = answered_by_member
        expect(CrmAiHandoff.find_by!(conversation: answered)).to have_attributes(reason: 'manual', status: 'acknowledged')

        [member, colleague, admin].each { |user| expect(ids(user: user)).to contain_exactly(waiting.display_id, handed_off.display_id) }
        expect(ids(type: 'waiting')).to eq([waiting.display_id])
        expect(ids('automatic')).not_to include(answered.display_id)
        expect(ids('mine')).to include(answered.display_id)
        expect(ids('mine', user: colleague)).not_to include(answered.display_id)
      end

      it 'comes back when the customer writes again, until someone answers' do
        answered = answered_by_member
        travel(1.minute)
        says(answered, :incoming)
        expect(ids).to include(answered.display_id)

        says(answered, :outgoing, sender: colleague, private: true)
        says(answered, :outgoing, sender: colleague, status: :failed)
        expect(ids).to include(answered.display_id)

        says(answered, :outgoing, sender: colleague)
        expect(ids).not_to include(answered.display_id)
      end

      it 'keeps an open handoff, whatever was said last' do
        says(handed_off, :incoming)
        says(handed_off, :outgoing, sender: ai_agent.agent_bot)

        expect(ids).to include(handed_off.display_id)
      end

      it 'keeps an attended handoff until someone answers the customer' do
        says(handed_off, :incoming)
        fixed = says(handed_off, :outgoing, sender: ai_agent.agent_bot)
        CrmOutboundMessage.create!(account: account, inbox: ai_inbox, conversation: handed_off, content: 'Vou chamar uma pessoa.',
                                   source_type: 'ai_handoff', status: :sent, scheduled_at: Time.current, message: fixed)
        CrmAiHandoff.find_by(conversation: handed_off).acknowledge!(colleague)
        expect(ids).to include(handed_off.display_id)

        says(handed_off, :outgoing, sender: colleague)
        expect(ids).not_to include(handed_off.display_id)
        expect(ids('mine', user: colleague)).to include(handed_off.display_id)
      end

      it 'keeps what the AI asked the team until a person answers: a macro does not' do
        CrmAiHandoff.find_by(conversation: handed_off).update!(reason: 'requested_by_ai', pending_question: 'Abre sábado?')
        run = create(:macro, account: account).then { |macro| MacroRun.start(macro: macro, conversation: handed_off, user: colleague) }
        says(handed_off, :incoming)
        says(handed_off, :outgoing, sender: colleague, content_attributes: { macro_run_id: run.id })
        expect(CrmAiHandoff.find_by(conversation: handed_off).status).to eq('acknowledged')
        expect(ids).to include(handed_off.display_id)

        says(handed_off, :outgoing, sender: colleague)
        expect(ids).not_to include(handed_off.display_id)
      end

      it 'keeps a conversation with a case that waits for the team, new or taken' do
        answered = answered_by_member
        item = SupportCase.create!(conversation: answered, title: 'Prazo', details: 'Confirmar o prazo')
        expect(ids).to include(answered.display_id)

        item.acknowledge!(colleague)
        expect(ids).to include(answered.display_id)

        item.update!(waiting_on: SupportCase::WAITING_CUSTOMER)
        expect(ids).not_to include(answered.display_id)
      end

      it 'stays in the queue of the team it was transferred to, until someone of it answers' do
        answered = answered_by_member
        answered.update!(assignee: member)
        team = create(:team, account: account, allow_auto_assign: false)
        travel(1.minute)
        post "#{path}/#{answered.display_id}/transfer", params: { team_id: team.id }, headers: member.create_new_auth_token
        expect(ids(user: colleague)).to include(answered.display_id)

        travel(1.minute)
        says(answered, :outgoing, sender: colleague)
        expect(ids(user: colleague)).not_to include(answered.display_id)
      end

      it 'applies when the AI cannot answer now or left the inbox too' do
        answered = answered_by_member
        CrmAiProviderKey.find_by(account: account).destroy!
        expect(ids).to include(with_ai.display_id)
        expect(ids).not_to include(answered.display_id)

        ai_agent.crm_ai_agent_inboxes.destroy_all
        expect(ids).not_to include(answered.display_id)
      end

      it 'leaves every tab once resolved' do
        answered = answered_by_member
        answered.resolved!

        expect(ids).not_to include(answered.display_id)
        expect(ids('mine')).not_to include(answered.display_id)
      end

      it 'reads the messages of the whole list in one query' do
        answered_by_member
        queries = lambda do
          sql = []
          counter = ->(*, payload) { sql << payload[:sql] if payload[:sql].include?('person_answered') }
          ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { ids }
          sql.size
        end
        expect(queries.call).to eq(1)

        3.times { conversation_in(ai_inbox).tap { |item| says(item, :outgoing, sender: member) } }
        expect(queries.call).to eq(1)
      end
    end

    # rubocop:disable RSpec/MultipleMemoizedHelpers
    describe 'search (q)' do
      let(:joana) { create(:contact, account: account, name: '[TESTE] Joana Exemplo', phone_number: '+5511900004321') }
      let!(:found) { conversation_in(ai_inbox, contact: joana, waiting_since: 1.hour.ago) }

      before do
        create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :incoming, content: 'Quero a chave Pix')
        create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :outgoing, content: 'Fatura enviada')
        create(:message, conversation: mine, account: account, inbox: people_inbox, message_type: :incoming, content: 'fatura de dezembro')
        create(:message, conversation: mine, account: account, inbox: people_inbox, message_type: :incoming, content: 'Obrigado')
        create(:crm_ai_handoff, account: account, conversation: found, crm_ai_agent: ai_agent, reason: 'requested_by_ai')
      end

      def search(text, **params)
        get path, params: { q: text, **params }, headers: member.create_new_auth_token
        response.parsed_body
      end

      it 'finds by name, phone in any format and conversation number', :aggregate_failures do
        expect(search('joana')['payload'].pluck('id')).to eq([found.display_id])
        expect(search('(11) 90000-4321')['payload'].pluck('id')).to eq([found.display_id])
        expect(search("##{found.display_id}")['payload'].pluck('id')).to eq([found.display_id])
        expect(search(found.display_id.to_s)['payload'].pluck('id')).to include(found.display_id)
        expect(search('#999999')['payload']).to be_empty
      end

      it "finds by the customer's last message only, and counts the matches of every tab", :aggregate_failures do
        body = search('pix')
        expect(body['payload'].pluck('id')).to eq([waiting.display_id])
        expect(body['meta']).to include('query' => 'pix')
        expect(body['meta']['counts']).to eq('queue' => 1, 'automatic' => 0, 'mine' => 0, 'team' => 0, 'pending' => 0)

        # Ours ("Fatura enviada") and an older message of the customer do not count.
        body = search('fatura')
        expect(body['payload']).to be_empty
        expect(body['meta']['counts']).to eq('queue' => 0, 'automatic' => 0, 'mine' => 0, 'team' => 0, 'pending' => 0)

        body = search('obrigado', tab: 'mine')
        expect(body['payload'].pluck('id')).to eq([mine.display_id])
        expect(body['meta']['counts']).to include('mine' => 1, 'team' => 1, 'queue' => 0)
      end

      it 'narrows the type counts too, and treats the text as plain text', :aggregate_failures do
        expect(search('joana')['meta']['type_counts']).to eq('handoff' => 1, 'case' => 0, 'waiting' => 0)
        expect(search('100%_')['payload']).to be_empty
        expect(search('   ')['meta']['query']).to be_nil
      end

      it 'searches only what the person can see' do
        get path, params: { q: 'joana' }, headers: outsider.create_new_auth_token
        expect(response.parsed_body['payload']).to be_empty
      end

      it 'leaves the search out of a link to one conversation' do
        expect(search('nada disso', conversation_id: found.display_id)['payload'].pluck('id')).to eq([found.display_id])
      end
    end
    # rubocop:enable RSpec/MultipleMemoizedHelpers

    it 'needs a signed-in user of the account' do
      get path
      expect(response).to have_http_status(:unauthorized)

      get path, headers: create(:user).create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET index, Pendências' do
    def analysed(conversation, situation, at: 1.hour.ago)
      conversation.update_columns(last_activity_at: at) # rubocop:disable Rails/SkipsModelValidations
      CrmAiConversationAnalysis.create!(account: account, conversation: conversation, situation: situation, reason: 'Motivo',
                                        next_step: 'Responder', analyzed_at: Time.current)
    end

    it 'lists what the AI found waiting for the team, replies first, with the result on every card' do
      promise = conversation_in(people_inbox, status: :resolved, assignee: colleague).tap { |item| analysed(item, 'team_promise', at: 1.minute.ago) }
      reply = conversation_in(people_inbox, status: :snoozed).tap { |item| analysed(item, 'needs_reply', at: 2.hours.ago) }
      conversation_in(people_inbox, status: :resolved).tap { |item| analysed(item, 'waiting_customer') }

      get path, params: { tab: 'pending' }, headers: member.create_new_auth_token
      body = response.parsed_body
      expect(body['payload'].pluck('id')).to eq([reply.display_id, promise.display_id])
      expect(body['meta']['counts']['pending']).to eq(2)
      expect(body['payload'].first['ai_analysis']).to include('situation' => 'needs_reply', 'next_step' => 'Responder')

      get path, params: { tab: 'pending', type: 'team_promise' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([promise.display_id])
      expect(response.parsed_body['meta']['type']).to eq('team_promise')
    end

    it 'leaves out a conversation still being answered, in this tab and on the cards of the others' do
      going = conversation_in(people_inbox, assignee: colleague).tap { |item| analysed(item, 'needs_reply') }
      conversation_in(ai_inbox, status: :pending).tap { |item| analysed(item, 'team_promise') }

      get path, params: { tab: 'pending' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload']).to be_empty
      expect(response.parsed_body['meta']['counts']['pending']).to eq(0)

      get path, params: { tab: 'team' }, headers: member.create_new_auth_token
      card = response.parsed_body['payload'].find { |item| item['id'] == going.display_id }
      expect(card).to include('ai_analysis' => nil)
    end

    it 'leaves out what a person marked as done and what was read before the conversation was resolved' do
      done = conversation_in(people_inbox, status: :resolved)
      analysed(done, 'needs_reply').settle!(member)
      before = conversation_in(people_inbox, status: :resolved).tap { |item| analysed(item, 'needs_reply') }
      CrmAiConversationAnalysis.outdate!(before, 1.minute.from_now)

      get path, params: { tab: 'pending' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload']).to be_empty
      expect(response.parsed_body['meta']['counts']['pending']).to eq(0)
    end
  end

  describe 'POST take' do
    let(:conversation) { conversation_in(ai_inbox, status: :pending) }

    it 'assigns the conversation to the person and pauses the AI' do
      alert = create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent)

      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to include('id' => conversation.display_id, 'assignee_name' => member.name, 'status' => 'open')
      expect(alert.reload).to have_attributes(status: 'acknowledged', acknowledged_by: member)
      expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)
    end

    it 'pauses the AI with a manual handoff when there was no alert' do
      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(CrmAiHandoff.find_by(conversation: conversation)).to have_attributes(reason: 'manual', status: 'acknowledged', acknowledged_by: member)
    end

    it 'does not take a conversation someone else has' do
      conversation.update!(assignee: colleague)

      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('already_taken')
      expect(conversation.reload.assignee).to eq(colleague)
      expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
    end

    it 'takes it from someone else once the customer waited the idle time' do
      account.update!(assignee_idle_minutes: 30)
      conversation.update!(assignee: colleague, waiting_since: 45.minutes.ago)

      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload.assignee).to eq(member)
      expect(conversation.messages.activity.last.content).to include(member.name, colleague.name)
      expect(colleague.notifications.last).to have_attributes(notification_type: 'conversation_taken_over')
    end

    it 'hides conversations of other inboxes and accounts' do
      post "#{path}/#{conversation.display_id}/take", headers: outsider.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      other_admin = create(:user, account: create(:account), role: :administrator)
      post "/api/v1/accounts/#{other_admin.accounts.first.id}/crm/attendance/#{conversation.display_id}/take",
           headers: other_admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(conversation.reload.assignee).to be_nil
    end
  end

  describe 'POST transfer' do
    let(:conversation) { conversation_in(people_inbox, assignee: member) }
    let(:transfer_path) { "#{path}/#{conversation.display_id}/transfer" }

    it 'passes the conversation to another person with a private note' do
      post transfer_path, params: { assignee_id: colleague.id, note: ' Cliente quer desconto ' }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload.assignee).to eq(colleague)
      note = conversation.messages.where(private: true).last
      expect(note).to have_attributes(content: 'Cliente quer desconto', sender: member, message_type: 'outgoing')
    end

    it 'passes the conversation to a team, which sees it in the queue' do
      team = create(:team, account: account, allow_auto_assign: false)

      post transfer_path, params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      expect(conversation.messages.where(private: true)).to be_empty
      get path, headers: colleague.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(conversation.display_id)
    end

    it 'never gives the conversation back to the person passing it to an auto-assigning team' do
      team = create(:team, account: account, allow_auto_assign: true)
      create(:team_member, team: team, user: member)
      auto_assign_to(member)

      post transfer_path, params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      get path, headers: colleague.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(conversation.display_id)
    end

    it 'lets an auto-assigning team pick one of its people' do
      team = create(:team, account: account, allow_auto_assign: true)
      create(:team_member, team: team, user: colleague)
      auto_assign_to(colleague)

      post transfer_path, params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to have_attributes(team: team, assignee: colleague)
    end

    it 'keeps the AI paused when a conversation of an AI inbox goes to a team' do
      ai_conversation = conversation_in(ai_inbox, assignee: member)
      team = create(:team, account: account, allow_auto_assign: false)

      post "#{path}/#{ai_conversation.display_id}/transfer", params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(CrmAiHandoff.paused_for?(ai_conversation)).to be(true)
      get path, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(ai_conversation.display_id)
    end

    it 'refuses people who cannot answer the inbox, a missing target and long notes' do
      post transfer_path, params: { assignee_id: outsider.id }, headers: member.create_new_auth_token
      expect(response.parsed_body['error']).to eq('not_assignable')

      post transfer_path, params: {}, headers: member.create_new_auth_token
      expect(response.parsed_body['error']).to eq('target_missing')

      post transfer_path, params: { assignee_id: colleague.id, note: 'a' * 1001 }, headers: member.create_new_auth_token
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('note_long')
      expect(conversation.reload.assignee).to eq(member)
    end

    it 'lets only the assignee or an administrator transfer' do
      post transfer_path, params: { assignee_id: member.id }, headers: colleague.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      post transfer_path, params: { assignee_id: colleague.id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(conversation.reload.assignee).to eq(colleague)
    end

    it 'does not use a team or person of another account' do
      other_account = create(:account)
      post transfer_path, params: { team_id: create(:team, account: other_account).id }, headers: member.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      post transfer_path, params: { assignee_id: create(:user, account: other_account).id }, headers: member.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(conversation.reload.assignee).to eq(member)
    end
  end

  describe 'GET targets' do
    let(:conversation) { conversation_in(people_inbox, assignee: member) }

    it 'lists the people of the inbox and the teams' do
      team = create(:team, account: account, name: 'vendas')

      get "#{path}/#{conversation.display_id}/targets", headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['agents'].pluck('id')).to contain_exactly(admin.id, member.id, colleague.id)
      expect(response.parsed_body['teams']).to eq([{ 'id' => team.id, 'name' => 'vendas' }])
    end
  end
end
