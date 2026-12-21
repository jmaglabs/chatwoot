require 'rails_helper'

# "Bloquear IA" (CrmContactAiBlock): every way the AI could answer, read or call
# the contact stays shut, in any inbox, while the tools that help the team work.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'AI blocked for a contact' do
  # rubocop:enable RSpec/DescribeClass
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let!(:agent) { create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) } }

  def customer_says(conversation, text = 'Olá')
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  describe 'new and reopened conversations' do
    it 'starts open for the team when only the AI answers in the inbox', :aggregate_failures do
      CrmContactAiBlock.block!(contact)

      expect(create(:conversation, account: account, inbox: inbox, contact: contact)).to be_open
      expect(create(:conversation, account: account, inbox: inbox)).to be_pending
    end

    it 'reopens a resolved conversation for the team, not for the AI' do
      conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
      conversation.resolved!
      CrmContactAiBlock.block!(contact)

      customer_says(conversation)

      expect(conversation.reload).to be_open
    end

    it 'keeps an external bot answering, since it is not the AI' do
      bot_inbox = create(:inbox, account: account)
      create(:agent_bot_inbox, inbox: bot_inbox, agent_bot: create(:agent_bot, account: account))
      CrmContactAiBlock.block!(contact)

      expect(bot_inbox.bot_answers?(contact)).to be(true)
      expect(inbox.bot_answers?(contact)).to be(false)
    end
  end

  describe 'AI agent answers' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }

    it 'does not even queue the job of the AI agent' do
      CrmContactAiBlock.block!(contact)

      expect { customer_says(conversation) }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
    end

    it 'has no agent in charge and drops an answer still in the queue', :aggregate_failures do
      message = customer_says(conversation)
      CrmContactAiBlock.block!(contact)

      expect(Crm::AiAgents::TurnGuard.new(message, conversation).agent).to be_nil
      expect(Crm::AiAgents.delivery_skip_reason(conversation.reload)).to eq('contact_ai_blocked')

      CrmContactAiBlock.unblock!(contact)
      expect(Crm::AiAgents.delivery_skip_reason(conversation.reload)).to be_nil
    end

    it 'does not let a case message of the AI go out' do
      CrmContactAiBlock.block!(contact)

      expect(Crm::SupportCases.delivery_block(conversation.reload)).to eq('contact_ai_blocked')
    end
  end

  describe 'the AI client, last safety net' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }

    before do
      create(:crm_ai_setting, :active, account: account)
      CrmContactAiBlock.block!(contact)
    end

    it 'refuses what talks to or reads the customer, without calling the provider or recording usage', :aggregate_failures do
      %w[agent router faq_answer classify_reply voice_reply web_search].each do |feature|
        client = Crm::Ai::Client.new(account: account, feature: feature, conversation: conversation)
        expect { expect(client.chat(prompt: 'Oi').blocked_reason).to eq(:contact_ai_blocked) }.not_to change(CrmAiUsage, :count)
      end
    end

    it 'still helps the team with a suggestion for the reply' do
      client = Crm::Ai::Client.new(account: account, feature: 'reply_suggestion', conversation: conversation)

      expect(client.chat(prompt: 'Oi').blocked_reason).not_to eq(:contact_ai_blocked)
    end
  end

  describe 'follow-ups' do
    it 'reads the reply of the customer with the step keywords only' do
      conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
      CrmContactAiBlock.block!(contact)
      run = instance_double(CrmFollowupRun, conversation: conversation, account: account)
      allow(Crm::Ai::Client).to receive(:new)
      step = { 'categories' => [{ 'key' => 'yes', 'label' => 'Sim' }] }

      outcome = Crm::Followups::AiClassifier.new(run: run, step: step, message: customer_says(conversation, 'sim')).perform

      expect(outcome).to have_attributes(status: 'blocked', reason: 'contact_ai_blocked')
      expect(Crm::Ai::Client).not_to have_received(:new)
    end
  end

  describe 'the FAQ pilot' do
    it 'leaves the contact with the AI blocked to the team' do
      conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
      message = customer_says(conversation)
      CrmContactAiBlock.block!(contact)

      with_modified_env(CRM_TRIAGE_PILOT_INBOX_ID: inbox.id.to_s) do
        agent.crm_ai_agent_inboxes.destroy_all
        expect(SupportTriage::Pilot.accepts_message?(message)).to be(false)
        CrmContactAiBlock.unblock!(contact)
        expect(SupportTriage::Pilot.accepts_message?(message)).to be(true)
      end
    end
  end

  describe 'phone calls' do
    it 'sends the call to people instead of the voice AI' do
      inbound = TwilioVoice::Inbound.allocate
      CrmContactAiBlock.block!(contact)

      expect(inbound.send(:ai_may_answer?, contact)).to be(false)
      expect(inbound.send(:ai_may_answer?, create(:contact, account: account))).to be(true)
    end
  end

  describe 'bulk actions and the contact list' do
    let(:user) { create(:user, account: account, role: :administrator) }
    let(:other) { create(:contact, account: account, email: 'outro@example.com') }

    def operation(action)
      instance_double(BulkOperations::Operation, action: action, user_id: user.id, labels: [])
    end

    it 'blocks and frees many contacts, with the audit log', :aggregate_failures do
      expect(BulkOperations::ItemAction.new(operation('ai_block')).perform(contact)).to be_nil
      expect(BulkOperations::ItemAction.new(operation('ai_block')).perform(contact)).to be_nil
      expect(CrmContactAiBlock.find_by(contact: contact).created_by).to eq(user)
      audits = Audited::Audit.where(auditable_type: 'Contact', auditable_id: contact.id)
      expect(audits.where(action: 'ai_block').pluck(:audited_changes, :user_id)).to eq([[{ 'source' => 'bulk' }, user.id]])

      BulkOperations::ItemAction.new(operation('ai_unblock')).perform(contact)
      expect(CrmContactAiBlock.blocked?(contact)).to be(false)
      expect(audits.where(action: 'ai_unblock').count).to eq(1)
    end

    it 'lists only the contacts with the AI blocked, visitors too' do
      CrmContactAiBlock.block!(contact)
      other

      expect(ContactListFinder.new(account, user, { ai_blocked: 'true' }).perform).to contain_exactly(contact)
    end
  end

  describe 'merging contacts' do
    it 'keeps the AI away from the merged contact when it was blocked for either one' do
      base = create(:contact, account: account)
      CrmContactAiBlock.block!(contact)

      ContactMergeAction.new(account: account, base_contact: base, mergee_contact: contact).perform

      expect(CrmContactAiBlock.blocked?(base)).to be(true)
    end
  end
end
