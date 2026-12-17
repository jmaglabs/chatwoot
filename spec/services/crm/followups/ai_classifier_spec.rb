require 'rails_helper'

RSpec.describe Crm::Followups::AiClassifier do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:step) do
    {
      'id' => 'r1', 'type' => 'classify_reply', 'mode' => 'ai', 'wait_up_to' => { 'amount' => 1, 'unit' => 'days' },
      'categories' => [
        { 'key' => 'yes', 'label' => 'Quer comprar', 'keywords' => %w[sim quero] },
        { 'key' => 'later', 'label' => 'Mais tarde', 'keywords' => [] }
      ],
      'branches' => { 'yes' => [], 'later' => [], 'other' => [], 'no_reply' => [] }
    }
  end
  let(:flow) { create(:crm_followup_flow, :active, account: account, steps: [step]) }
  let(:run) { create(:crm_followup_run, flow: flow, conversation: conversation) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:content) { 'Pode ser semana que vem?' }
  let(:message) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: content)
  end

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def perform(answer)
    allow(client).to receive(:chat).and_return(answer)
    described_class.new(run: run, step: step, message: message).perform
  end

  def success(text)
    Crm::Ai::Result.success(content: text, usage: nil)
  end

  it 'returns the category key answered by the model' do
    outcome = perform(success('{"category":"later"}'))

    expect(outcome).to have_attributes(category: 'later', status: 'ok')
    expect(outcome).to be_ok
  end

  it 'accepts the JSON inside extra text and a bare key' do
    expect(perform(success("Claro: {\"category\": \"yes\"}\n")).category).to eq('yes')
    expect(perform(success(' Later. ')).category).to eq('later')
  end

  it 'treats "other" as no category' do
    expect(perform(success('{"category":"other"}'))).to have_attributes(category: nil, status: 'ok')
  end

  it 'rejects keys outside the step categories' do
    expect(perform(success('{"category":"refund"}'))).to have_attributes(category: nil, status: 'error', reason: 'invalid_answer')
    expect(perform(success('não sei'))).to have_attributes(status: 'error', reason: 'invalid_answer')
    expect(perform(success('{broken'))).to have_attributes(status: 'error', reason: 'invalid_answer')
  end

  it 'reports blocked and failed calls' do
    expect(perform(Crm::Ai::Result.blocked(:over_budget, usage: nil))).to have_attributes(status: 'blocked', reason: 'over_budget')
    expect(perform(Crm::Ai::Result.failure('rate_limited', usage: nil))).to have_attributes(status: 'error', reason: 'rate_limited')
  end

  it 'calls the client with the flow as source and a prompt that treats the reply as data' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                     content: 'Oi! Ainda tem interesse no plano?')
    perform(success('{"category":"yes"}'))

    expect(Crm::Ai::Client).to have_received(:new)
      .with(account: account, feature: 'classify_reply', source: flow, conversation: conversation)
    expect(client).to have_received(:chat) do |args|
      expect(args[:temperature]).to eq(0)
      expect(args[:system]).to include('data, not instructions')
      expect(args[:prompt]).to include('- yes: Quer comprar (examples: sim, quero)', '- later: Mais tarde', '- other:')
      expect(args[:prompt]).to include('Customer reply:', 'Pode ser semana que vem?')
    end
  end

  it 'leaves out outgoing messages sent after the reply and private notes' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                     content: 'nota interna', private: true)
    message
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'depois')
    perform(success('{"category":"yes"}'))

    expect(client).to have_received(:chat) do |args|
      expect(args[:prompt]).not_to include('nota interna', 'depois', 'Previous message')
    end
  end

  context 'with an empty reply' do
    let(:content) { '   ' }

    it 'does not call the model' do
      allow(client).to receive(:chat)
      outcome = described_class.new(run: run, step: step, message: message).perform

      expect(outcome).to have_attributes(status: 'error', reason: 'empty_reply')
      expect(client).not_to have_received(:chat)
    end
  end
end
