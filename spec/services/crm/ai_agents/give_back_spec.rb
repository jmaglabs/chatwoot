require 'rails_helper'

RSpec.describe Crm::AiAgents::GiveBack do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :open) }

  def handoff(reason, **attrs)
    create(:crm_ai_handoff, account: account, conversation: conversation, reason: reason, **attrs)
  end

  def support_case(**attrs)
    SupportCase.create!(conversation: conversation, title: 'Prazo', details: 'Confirmar o prazo', **attrs)
  end

  def message(type, **attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: type, **attrs)
  end

  describe '.needs_guidance?' do
    it 'asks for it when the AI asked the team something' do
      %w[requested_by_ai case_escalated tool_failed].each do |reason|
        item = handoff(reason)
        expect(described_class.needs_guidance?(conversation)).to be(true), reason
        item.release!
      end
    end

    it 'lets the others go back directly' do
      (CrmAiHandoff::REASONS - %w[requested_by_ai case_escalated tool_failed]).each do |reason|
        item = handoff(reason)
        expect(described_class.needs_guidance?(conversation)).to be(false), reason
        item.release!
      end
    end

    it 'asks for it whenever the screen shows what the AI could not answer' do
      handoff('customer_asked', pending_question: 'Tem desconto para aposentado?')

      expect(described_class.needs_guidance?(conversation)).to be(true)
    end

    it 'looks at every handoff that keeps the AI quiet, not only the last one' do
      doubt = handoff('requested_by_ai')
      handoff('manual', status: 'acknowledged')
      expect(described_class.needs_guidance?(conversation)).to be(true)

      doubt.release!
      expect(described_class.needs_guidance?(conversation)).to be(false)
    end

    it 'asks for it while a case waits for the team, not while it waits for the customer' do
      handoff('manual', status: 'acknowledged')
      item = support_case
      expect(described_class.needs_guidance?(conversation)).to be(true)

      item.update!(waiting_on: SupportCase::WAITING_CUSTOMER)
      expect(described_class.needs_guidance?(conversation)).to be(false)

      item.update!(waiting_on: nil, attention: SupportCase::CUSTOMER_ANSWERED)
      expect(described_class.needs_guidance?(conversation)).to be(true)

      item.resolve!(resolution: 'Resolvido', user: nil)
      expect(described_class.needs_guidance?(conversation)).to be(false)
    end

    it 'ignores the cases of an account without the module' do
      support_case
      account.disable_features!('support_cases')

      expect(described_class.needs_guidance?(conversation.reload)).to be(false)
    end
  end

  describe '.taken?' do
    let(:person) { create(:user, account: account) }

    before do
      account.update!(new_conversations_pending: true)
      create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
      conversation.update_columns(status: 0, assignee_id: nil) # rubocop:disable Rails/SkipsModelValidations
      conversation.reload
    end

    def taken?
      described_class.taken?(conversation)
    end

    it 'is false while the AI waits for someone, whoever opened it' do
      handoff('requested_by_ai')
      expect(taken?).to be(false)
    end

    it 'is true with someone assigned, an alert attended or no alert waiting' do
      expect(taken?).to be(true)
      alert = handoff('requested_by_ai')
      conversation.update!(assignee: person)
      expect(taken?).to be(true)

      conversation.update!(assignee: nil)
      expect(taken?).to be(false)
      alert.acknowledge!(person)
      expect(taken?).to be(true)
    end

    it 'is true once it was snoozed: someone put it aside' do
      handoff('requested_by_ai')
      conversation.update!(status: :snoozed)
      expect(taken?).to be(true)
    end

    it 'does not take for an answer a note, a failed message or what an automation, a macro or the AI sent' do
      handoff('requested_by_ai')
      ignored = [{ private: true }, { status: :failed }, { additional_attributes: { campaign_id: 1 } },
                 { content_attributes: { automation_rule_id: 1 } }, { content_attributes: { crm_outbound_id: 1 } },
                 { content_attributes: { macro_run_id: 1 } }]
      ignored.each { |attrs| message(:outgoing, sender: person, **attrs) }
      message(:outgoing, sender: create(:agent_bot, account: account))
      CrmAiHandoff.update_all(status: 'open') # rubocop:disable Rails/SkipsModelValidations
      expect(taken?).to be(false)

      message(:outgoing, sender: person)
      CrmAiHandoff.update_all(status: 'open') # rubocop:disable Rails/SkipsModelValidations
      expect(taken?).to be(true)
    end

    it 'forgets the answers from before the AI had it back' do
      message(:outgoing, sender: person, created_at: 2.days.ago)
      CrmAiHandoff.delete_all
      handoff('manual', status: 'released', released_at: 1.day.ago)
      handoff('requested_by_ai')
      expect(taken?).to be(false)
    end

    it 'is false while pending, and everywhere without the rule' do
      handoff('manual', status: 'acknowledged')
      conversation.update_columns(status: 2) # rubocop:disable Rails/SkipsModelValidations
      expect(taken?).to be(false)

      conversation.update_columns(status: 0) # rubocop:disable Rails/SkipsModelValidations
      account.update!(new_conversations_pending: false)
      expect(described_class.taken?(Conversation.find(conversation.id))).to be(false)
    end
  end

  describe '.customer_waiting?' do
    it 'is false without a message of the customer or after an answer' do
      expect(described_class.customer_waiting?(conversation)).to be(false)

      message(:incoming)
      expect(described_class.customer_waiting?(conversation)).to be(true)

      message(:outgoing)
      expect(described_class.customer_waiting?(conversation)).to be(false)
    end

    it 'does not take a private note, a failed message or a fixed text of the AI for an answer' do
      message(:incoming)
      message(:outgoing, private: true)
      message(:outgoing, status: :failed)
      fixed = message(:outgoing)
      CrmOutboundMessage.create!(account: account, inbox: inbox, conversation: conversation, content: 'Vou chamar uma pessoa.',
                                 source_type: 'ai_handoff', status: :sent, scheduled_at: Time.current, message: fixed)

      expect(described_class.customer_waiting?(conversation)).to be(true)
    end

    it 'is false once the conversation is closed' do
      message(:incoming)
      conversation.update!(status: :resolved)

      expect(described_class.customer_waiting?(conversation)).to be(false)
    end
  end
end
