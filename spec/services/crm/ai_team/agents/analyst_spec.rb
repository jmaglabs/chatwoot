require 'rails_helper'

RSpec.describe Crm::AiTeam::Agents::Analyst do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:analyst) { described_class.new(account: account, user: user) }

  before do
    create_list(:conversation, 2, account: account)
    allow(Crm::AiTeam).to receive(:client).and_return(client)
  end

  context 'with the AI of the account ready' do
    before do
      allow(Crm::AiTeam).to receive(:provider_for).and_return(instance_double(Crm::Ai::AccountProvider))
      allow(client).to receive(:blocked_reason).and_return(nil)
    end

    it 'asks the model with the numbers of the account and no customer data' do
      contact = create(:contact, account: account, name: 'Maria Cliente', phone_number: '+5521999990000', email: 'maria@example.com')
      create(:conversation, account: account, contact: contact)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: ' Tivemos **3** conversas. ', usage: nil))

      reply = analyst.answer('Quantas conversas hoje?', history: [{ role: 'user', content: 'oi' }])

      expect(reply).to have_attributes(status: 'ok', content: 'Tivemos **3** conversas.', payload: { period: 'today' })
      expect(reply.actions.pluck(:type)).to eq(%w[link schedule])
      expect(client).to have_received(:chat) do |messages:, prompt:, system:, **|
        expect(messages).to eq([{ role: 'user', content: 'oi' }])
        expect(prompt).to eq('Quantas conversas hoje?')
        expect(system).to include('"created":3')
        expect(system).not_to include('Maria', '5521999990000', 'maria@example.com')
      end
    end

    it 'adds the custom instructions of an administrator after its rules' do
      CrmAiTeamAgent.create!(account: account, kind: 'analyst', custom_instructions: 'Compare sempre com a semana passada.')
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'ok', usage: nil))

      analyst.answer('Quantas conversas hoje?')

      expect(client).to have_received(:chat) do |system:, **|
        expect(system).to include('Extra instructions of the company', 'Compare sempre com a semana passada.')
        expect(system.index('Compare sempre')).to be > system.index('Never invent a number')
      end
    end

    it 'falls back to the numbers when the call fails' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))

      reply = analyst.answer('como estamos?')

      expect(reply.status).to eq('blocked')
      expect(reply.error_code).to eq('timeout')
      expect(reply.content).to include(I18n.t('crm_ai_team.analyst.fallback.why.failed'))
    end
  end

  it 'answers with the main numbers, without an AI call, when no AI is set up' do
    allow(Crm::AiTeam).to receive(:provider_for).and_return(nil)
    allow(client).to receive(:chat)

    reply = analyst.answer('Quantas conversas hoje?')

    expect(client).not_to have_received(:chat)
    expect(reply.status).to eq('blocked')
    expect(reply.error_code).to eq('provider_missing')
    expect(reply.content).to include(I18n.t('crm_ai_team.periods.today'), '**2**')
    expect(reply.content).to include(I18n.t('crm_ai_team.analyst.fallback.why.provider_missing'))
  end

  it 'leaves the emails of the Webmail out of the numbers' do
    allow(Crm::AiTeam).to receive(:provider_for).and_return(nil)
    email_inbox = create(:channel_email, account: account).inbox
    email_inbox.update!(name: '[TESTE] E-mail')
    email = create(:conversation, account: account, inbox: email_inbox)
    create(:message, account: account, inbox: email_inbox, conversation: email, message_type: :incoming)
    create(:reporting_event, account: account, inbox: email_inbox, conversation: email, name: 'conversation_resolved', value: 600)
    create(:crm_ai_handoff, account: account, conversation: email)

    data = Crm::AiTeam::AnalystData.new(account, Crm::AiTeam::Period.parse('hoje', account)).build

    expect(data[:conversations]).to include(created: 2, resolved: 0, open_now: 2, unassigned_open_now: 2)
    expect(data[:messages]).to eq(received: 0, sent: 0)
    expect(data[:response_times]).to include(resolution_avg_minutes: nil)
    expect(data[:inboxes].pluck(:name)).not_to include(email_inbox.name)
    expect(data[:ai]).to include(handoffs: 0)
  end

  it 'says when the monthly limit was reached' do
    allow(Crm::AiTeam).to receive(:provider_for).and_return(instance_double(Crm::Ai::AccountProvider))
    allow(client).to receive(:blocked_reason).and_return(:over_budget)

    reply = analyst.answer('resumo do mês passado')

    expect(reply.error_code).to eq('over_budget')
    expect(reply.content).to include(I18n.t('crm_ai_team.analyst.fallback.why.over_budget'))
  end
end
