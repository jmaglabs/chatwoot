require 'rails_helper'

RSpec.describe Conversations::PendingRule do
  include ActiveJob::TestHelper

  let(:account) { create(:account, new_conversations_pending: true) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }

  before { create(:inbox_member, inbox: inbox, user: agent) }

  after { Current.reset }

  def message(type = :incoming, **attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: type, **attrs)
  end

  def add_ai_agent
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end

  def add_bot
    create(:agent_bot, account: account).tap { |bot| create(:agent_bot_inbox, inbox: inbox, agent_bot: bot) }
  end

  describe 'a new conversation' do
    it 'is pending in an inbox without a bot and stays so whatever the customer writes' do
      message
      message
      expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
    end

    it 'is pending also when the account assigns it by itself' do
      expect(create(:conversation, account: account, inbox: inbox, assignee: agent)).to be_pending
    end

    it 'is as before for blocked contacts, WhatsApp groups and email' do
      blocked = create(:contact, account: account, blocked: true)
      email = create(:inbox, account: account, channel: create(:channel_email, account: account))

      expect(create(:conversation, account: account, inbox: inbox, contact: blocked)).to be_resolved
      expect(create(:conversation, account: account, inbox: inbox, group_chat: true)).to be_open
      expect(create(:conversation, account: account, inbox: email)).to be_open
    end

    it 'starts over, with nobody, when the customer writes after it is resolved' do
      Current.user = agent
      conversation.update!(assignee: agent)
      conversation.resolved!
      Current.reset

      message
      expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
    end

    describe 'imported snoozed from another system' do
      let(:import) { { 'import' => { 'source' => 'teste' } } }

      # The import saves the status straight in the database.
      before { conversation.update_columns(status: :snoozed, additional_attributes: import) } # rubocop:disable Rails/SkipsModelValidations

      it 'waits to be taken when the customer writes, and stays so' do
        2.times { message }
        expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)

        Current.user = agent
        conversation.update!(assignee: agent)
        expect(conversation).to be_open
      end

      it 'does not change with what the team or a blocked contact sends' do
        message(:outgoing, sender: agent)
        expect(conversation.reload).to be_snoozed

        conversation.contact.update!(blocked: true)
        message
        expect(conversation.reload).to be_snoozed
      end

      it 'opens as before when it has someone, was not imported or the rule is off' do
        conversation.update_columns(assignee_id: agent.id) # rubocop:disable Rails/SkipsModelValidations
        message
        expect(conversation.reload).to have_attributes(status: 'open', assignee: agent)

        conversation.update_columns(status: :snoozed, assignee_id: nil, additional_attributes: {}) # rubocop:disable Rails/SkipsModelValidations
        message
        expect(conversation.reload).to be_open

        account.update!(new_conversations_pending: false)
        conversation.reload.update_columns(status: :snoozed, additional_attributes: import) # rubocop:disable Rails/SkipsModelValidations
        message
        expect(conversation.reload).to be_open
      end
    end
  end

  describe 'who opens it' do
    it 'is the person who takes it or passes it to someone' do
      Current.user = create(:user, account: account)
      conversation.update!(assignee: agent)
      expect(conversation.reload).to have_attributes(status: 'open', assignee: agent)
    end

    it 'is not the system, an automation nor a team without anyone' do
      conversation.open!
      expect(conversation.reload).to be_pending
      conversation.update!(assignee: agent)
      expect(conversation.reload).to be_pending

      Current.user = agent
      Current.executed_by = create(:automation_rule, account: account)
      conversation.update!(assignee: nil, status: :open)
      expect(conversation.reload).to be_pending

      Current.executed_by = nil
      conversation.update!(team: create(:team, account: account, allow_auto_assign: true), status: :open)
      expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
    end
  end

  describe 'the AI and the bots' do
    it 'stays pending when a bot answers' do
      message(:outgoing, sender: add_bot)
      expect(conversation.reload).to be_pending
    end

    it 'waits for a person when the AI passes it on, and the AI stays quiet' do
      ai_agent = add_ai_agent
      Crm::AiAgents::Handoff.new(conversation: conversation, agent: ai_agent, reason: 'customer_asked').perform

      expect(conversation.reload).to be_pending
      expect(described_class.passed_to_team?(conversation)).to be(true)
      expect(described_class.needs_person?(conversation)).to be(true)
      clear_enqueued_jobs
      Crm::AiAgents::MessageJob.perform_now(message.id)
      expect(conversation.messages.outgoing.where(private: false)).to be_empty
    end

    it 'sends nothing more to a bot that passed it on' do
      add_bot
      conversation.bot_handoff!
      expect(conversation.reload).to have_attributes(status: 'pending', ai_assignee: nil)
      expect(CrmAiHandoff.alerts.where(conversation: conversation).count).to eq(1)

      incoming = message
      expect(AgentBots::WebhookJob).not_to receive(:perform_later)
      AgentBotListener.instance.message_created(Events::Base.new('message.created', Time.current, message: incoming))
    end

    it 'waits for a person, without an alert, after an answer from the phone' do
      add_ai_agent
      echo = message(:outgoing, sender: nil, content_attributes: { external_echo: true })
      CrmAiAgentListener.instance.message_created(Events::Base.new('message.created', Time.current, message: echo))

      expect(conversation.reload).to be_pending
      expect(CrmAiHandoff.where(conversation: conversation)).to contain_exactly(have_attributes(reason: 'manual', status: 'acknowledged'))
    end

    it 'stays pending when the external bot fails' do
      add_bot
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404 Not Found'))
      payload = { event: 'message_created', id: message.id }
      perform_enqueued_jobs(only: Conversations::ActivityMessageJob) do
        Webhooks::Trigger.execute('https://bot.example.com', payload, :agent_bot_webhook)
      end

      expect(conversation.reload).to be_pending
      expect(conversation.messages.activity.last.content).to eq(I18n.t('conversations.activity.agent_bot.error_waiting_for_team'))
    end
  end

  describe 'macros, automations and bulk actions' do
    before do
      Current.user = agent
      conversation.update!(assignee: agent)
      Current.reset
    end

    it 'skips "pendente" in a macro and does the rest' do
      macro = create(:macro, account: account, created_by: agent, updated_by: agent,
                             actions: [{ action_name: 'change_status', action_params: ['pending'] },
                                       { action_name: 'add_label', action_params: ['vip'] }])
      Macros::ExecutionService.new(macro, conversation, agent).perform

      expect(conversation.reload).to have_attributes(status: 'open', cached_label_list: 'vip')
      expect(enqueued_or_saved_notes).to include(I18n.t('conversations.activity.macro.pending_refused', macro: macro.name))
    end

    it 'skips it in an automation' do
      rule = create(:automation_rule, account: account, actions: [{ action_name: 'change_status', action_params: ['pending'] }])
      AutomationRules::ActionService.new(rule, account, conversation).perform
      expect(conversation.reload).to be_open
    end

    it 'skips it in bulk, and takes what the person opens' do
      other = create(:conversation, account: account, inbox: inbox, assignee: nil)
      bulk = ->(status) { { type: 'Conversation', ids: [conversation.display_id, other.display_id], fields: { status: status } } }

      BulkActionsJob.perform_now(account: account, user: agent, params: bulk.call('pending'))
      expect(conversation.reload).to be_open
      BulkActionsJob.perform_now(account: account, user: agent, params: bulk.call('open'))
      expect(other.reload).to have_attributes(status: 'open', assignee: agent)
    end

    def enqueued_or_saved_notes
      conversation.messages.activity.pluck(:content)
    end
  end

  describe 'what the team sees' do
    it 'counts and tells the pending conversations that wait for a person' do
      message
      builder = Conversations::UnreadCounts::Builder.new(account)
      expect(builder.unread_conversations).to contain_exactly(conversation)

      setting = agent.notification_settings.find_by(account: account)
      setting.update!(selected_push_flags: [:push_conversation_creation])
      event = Events::Base.new('conversation.created', Time.current, conversation: conversation)
      expect { NotificationListener.instance.conversation_created(event) }.to change(agent.notifications, :count).by(1)
    end

    it 'does not tell them while a bot answers' do
      add_bot
      event = Events::Base.new('conversation.created', Time.current, conversation: conversation)
      expect { NotificationListener.instance.conversation_created(event) }.not_to change(Notification, :count)
    end
  end
end
