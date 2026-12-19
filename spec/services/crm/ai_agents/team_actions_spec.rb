require 'rails_helper'

RSpec.describe Crm::AiAgents::TeamActions do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:person) { create(:user, account: account, role: :administrator, name: 'Ana') }
  let(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', capabilities: %w[handoff create_reminder add_label], handoff_assignee_id: person.id)
  end
  let(:actions) { Crm::AiAgents::Actions.new(agent: agent, conversation: conversation) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  def call(name, arguments)
    { id: "c-#{name}", name: name, arguments: arguments }
  end

  around { |example| travel_to(zone.parse('2026-12-21 10:00')) { example.run } }

  describe 'create_reminder' do
    it 'is offered only with a person to remind' do
      expect(actions.tool_names).to include('create_reminder')
      expect(actions.prompt_section).to include('### Reminders (create_reminder)', 'Ana')

      agent.update!(handoff_assignee_id: nil)
      fresh = Crm::AiAgents::Actions.new(agent: agent, conversation: conversation)
      expect(fresh.tool_names).not_to include('create_reminder')
      expect(fresh.prompt_section).not_to include('Reminders')
    end

    it 'creates a reminder in the account time zone, cancelled when the customer writes, once' do
      arguments = { 'remind_at' => '2026-12-22 15:30', 'note' => 'Ligar para o cliente' }
      lines = actions.apply([call('create_reminder', arguments)])
      Crm::AiAgents::Actions.new(agent: agent, conversation: conversation).apply([call('create_reminder', arguments)])

      reminder = ConversationReminder.sole
      expect(reminder).to have_attributes(user_id: person.id, created_by_id: nil, cancel_on_reply: true, note: 'Ligar para o cliente',
                                          remind_at: zone.parse('2026-12-22 15:30'))
      expect(lines.first).to include('Ana')
      expect(CrmAiActionEvent.where(action: 'create_reminder').count).to eq(1)
    end

    it 'refuses a date in the past or in a wrong format, with a line in the note' do
      lines = actions.apply([call('create_reminder', { 'remind_at' => '2026-12-20 09:00', 'note' => 'x' }),
                             call('create_reminder', { 'remind_at' => 'amanhã', 'note' => 'y' })])

      expect(ConversationReminder.count).to eq(0)
      expect(lines.size).to eq(2)
      expect(actions.results.pluck(:result)).to eq(%w[reminder_invalid reminder_invalid])
    end
  end

  describe 'add_label' do
    before do
      create(:label, account: account, title: 'vip')
      create(:label, account: account, title: 'orcamento')
    end

    it 'lists the account labels and adds only one that exists' do
      expect(actions.prompt_section).to include("### Labels (add_label)\n- orcamento\n- vip")

      actions.apply([call('add_label', { 'label' => 'VIP' }), call('add_label', { 'label' => 'nova' })])

      expect(conversation.reload.label_list).to eq(['vip'])
      expect(Label.where(account: account).count).to eq(2)
      expect(actions.results.pluck(:result, :detail)).to eq([%w[label_added vip], ['label_unknown', nil]])
      expect(CrmAiActionEvent.where(action: 'add_label').count).to eq(1)
    end

    it 'does nothing when the label is already there' do
      conversation.update!(label_list: ['vip'])

      actions.apply([call('add_label', { 'label' => 'vip' })])

      expect(actions.results.pluck(:result)).to eq(['label_present'])
      expect(CrmAiActionEvent.count).to eq(0)
    end

    it 'leaves out the labels that are only for contacts' do
      create(:label, account: account, title: 'cliente_antigo', applies_to: :contact)
      create(:label, account: account, title: 'suporte', applies_to: :conversation)

      expect(actions.prompt_section).to include("### Labels (add_label)\n- orcamento\n- suporte\n- vip")

      actions.apply([call('add_label', { 'label' => 'cliente_antigo' })])

      expect(conversation.reload.label_list).to be_empty
      expect(actions.results.pluck(:result)).to eq(['label_unknown'])
    end
  end
end
