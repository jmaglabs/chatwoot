require 'rails_helper'

RSpec.describe TwilioVoice::Ai::Finisher do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account) }
  let(:bot) { create(:agent_bot, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Sofia', agent_bot: bot) }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }
  let(:call) do
    create(:twilio_voice_call, inbox: channel.inbox, conversation: conversation, contact: conversation.contact, status: 'in_progress',
                               details: { 'ai' => { 'state' => 'answering', 'agent_id' => agent.id, 'started_at' => 1.minute.ago.to_i } })
  end
  let(:setup) { instance_double(TwilioVoice::Ai::Setup, agent: agent, model: 'gpt-realtime-2.1-mini', message?: false) }
  let(:handoff) { instance_double(Crm::AiAgents::Handoff, perform: true) }

  def session(outcome:, reason: nil, **extra)
    instance_double(TwilioVoice::Ai::Session, outcome: outcome, reason: reason, summary: 'Quer falar do pedido 123.',
                                              error_code: nil, seconds: 42, cost_cents: 3.25, greeting_ms: 700,
                                              latencies_ms: [600, 900], input_tokens: 1000, output_tokens: 400,
                                              transcript: [%w[ai Olá!], ['caller', 'Quero um atendente.']], **extra)
  end

  before { allow(Crm::AiAgents::Handoff).to receive(:new).and_return(handoff) }

  it 'saves the result, the cost and a private note once, without passing the call on when the AI ended it' do
    finisher = described_class.new(call: call, setup: setup, session: session(outcome: 'ended'))
    2.times { finisher.perform }

    expect(call.reload.details['ai']).to include('state' => 'finished', 'outcome' => 'ended', 'seconds' => 42, 'cost_cents' => 3.25,
                                                 'latency_ms_avg' => 750, 'latency_ms_max' => 900, 'turns' => 2)
    expect(call.details['ai'].to_json).not_to include('Quero um atendente')
    expect(CrmAiUsage.where(feature: 'voice_call').count).to eq(1)
    expect(CrmAiUsage.last).to have_attributes(input_tokens: 1000, output_tokens: 400, latency_ms: 750, status: 'ok', provider: 'openai')
    note = conversation.messages.where(private: true).sole
    expect(note).to have_attributes(sender: bot, source_id: "twilio_voice_ai_#{call.id}")
    expect(note.content).to include('Sofia', 'Quer falar do pedido 123.', 'Quero um atendente.')
    expect(Crm::AiAgents::Handoff).not_to have_received(:new)
  end

  it 'keeps in the note what was said, without filling variables' do
    described_class.new(call: call, setup: setup, session: session(outcome: 'ended', transcript: [%w[caller {{account.name}}]])).perform

    expect(conversation.messages.where(private: true).sole.content).to include('{{account.name}}')
  end

  it 'hands the conversation to the agents with the reason of the transfer' do
    described_class.new(call: call, setup: setup, session: session(outcome: 'handoff', reason: 'customer_asked')).perform

    expect(Crm::AiAgents::Handoff).to have_received(:new)
      .with(agent: agent, conversation: conversation, reason: 'customer_asked', summary: 'Quer falar do pedido 123.')
  end

  it 'passes a failed call on as AI unavailable and a limit as requested by the AI' do
    described_class.new(call: call, setup: setup, session: session(outcome: 'failed', reason: 'provider_error')).perform
    expect(Crm::AiAgents::Handoff).to have_received(:new).with(hash_including(reason: 'ai_unavailable'))

    other = create(:twilio_voice_call, inbox: channel.inbox, conversation: conversation, status: 'in_progress', details: { 'ai' => {} })
    described_class.new(call: other, setup: setup, session: session(outcome: 'handoff', reason: 'time_limit')).perform
    expect(Crm::AiAgents::Handoff).to have_received(:new).with(hash_including(reason: 'requested_by_ai'))
  end

  it 'saves a message taken after a transfer nobody answered, without a new handoff' do
    account.update!(locale: 'pt_BR')
    message_setup = instance_double(TwilioVoice::Ai::Setup, agent: agent, model: 'gpt-realtime-2.1-mini', message?: true)
    described_class.new(call: call, setup: message_setup, session: session(outcome: 'ended')).perform

    expect(call.reload.details['ai']).to include('outcome' => 'ended', 'message_taken' => true)
    expect(conversation.messages.where(private: true).sole.content).to include('recado anotado', 'Quer falar do pedido 123.')
    expect(Crm::AiAgents::Handoff).not_to have_received(:new)

    other = create(:twilio_voice_call, inbox: channel.inbox, conversation: conversation, status: 'in_progress', details: { 'ai' => {} })
    described_class.new(call: other, setup: message_setup, session: session(outcome: 'failed')).perform
    expect(other.reload.details['ai']).not_to have_key('message_taken')
    expect(Crm::AiAgents::Handoff).not_to have_received(:new)
  end

  it 'marks a refused stream as failed so the call rings the agents' do
    described_class.refused(call, 'invalid_token')

    expect(call.reload.details['ai']).to include('state' => 'finished', 'outcome' => 'failed', 'error_code' => 'invalid_token')
  end
end
