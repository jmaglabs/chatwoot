require 'rails_helper'

# The AI agent while nobody of the team answers the inbox (aba Saudação e horários).
RSpec.describe Crm::AiAgents::HumanAway do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                              validate_provider_config: false).inbox.tap { |item| item.update!(timezone: 'America/Sao_Paulo') }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:handoff_call) { { id: 'c1', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Quer uma pessoa' } } }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    agent = create(:crm_ai_agent, account: account, name: 'Luna', handoff_message: 'Vou chamar uma pessoa.')
    agent.crm_ai_agent_inboxes.create!(inbox: inbox)
  end

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def respond(message)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::AiAgents::Responder.new(message).perform }
  end

  def handoff_texts
    CrmOutboundMessage.where(conversation: conversation, source_type: 'ai_handoff').pluck(:content)
  end

  def answer_with_handoff
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Um momento.', tool_calls: [handoff_call], usage: nil))
  end

  it 'tells the customer the away message instead of the handoff message, and still hands off' do
    inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Hoje não temos atendimento humano. Voltamos amanhã às 8h.' })
    answer_with_handoff

    respond(customer_says('Quero falar com uma pessoa'))

    expect(handoff_texts).to eq(['Hoje não temos atendimento humano. Voltamos amanhã às 8h.'])
    expect(CrmAiHandoff.find_by!(conversation: conversation)).to have_attributes(reason: 'customer_asked', status: 'open')
  end

  it 'says when the team returns when the away period has no message' do
    travel_to zone.local(2026, 12, 25, 10) do
      inbox.update!(auto_reply_settings: { periods: [{ starts_at: '2026-12-24T18:00', ends_at: '2026-12-26T08:00' }] })
      answer_with_handoff

      respond(customer_says('Atendente, por favor'))
    end

    expect(handoff_texts).to eq([I18n.t('crm_ai_agents.away.handoff_until', locale: :pt_BR, until: '26/12 às 08:00')])
  end

  it 'keeps the handoff message while the team is there' do
    answer_with_handoff

    respond(customer_says('Quero falar com uma pessoa'))

    expect(handoff_texts).to eq(['Vou chamar uma pessoa.'])
  end

  it 'tells the model that nobody of the team is available and when it is back' do
    travel_to zone.local(2026, 12, 25, 10) do
      inbox.update!(auto_reply_settings: { away_message: 'Recesso de Natal.',
                                           periods: [{ starts_at: '2026-12-24T18:00', ends_at: '2026-12-26T08:00' }] })
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Olá!', tool_calls: [], usage: nil))

      respond(customer_says('Oi'))
    end

    expect(client).to have_received(:chat).with(hash_including(system: include('Nobody of the team is available now',
                                                                               '26/12 às 08:00', 'Recesso de Natal.')))
  end

  it 'leaves the AI as it was when the inbox turned "a IA avisa" off' do
    inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Sem atendimento humano.', ai_informs: false })
    answer_with_handoff

    respond(customer_says('Quero falar com uma pessoa'))

    expect(handoff_texts).to eq(['Vou chamar uma pessoa.'])
  end

  it 'leaves the model prompt as it was while the team is there' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Olá!', tool_calls: [], usage: nil))

    respond(customer_says('Oi'))

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('Nobody of the team') }))
  end
end
