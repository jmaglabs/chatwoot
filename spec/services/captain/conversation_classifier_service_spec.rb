require 'rails_helper'

RSpec.describe Captain::ConversationClassifierService do
  let(:conversation) { create(:conversation) }
  let(:endpoint) { 'https://openrouter.ai/api/v1/systemone' }
  let(:response) do
    { model: 'typesafe/jev-1.14-20261014', answers: { priority: { type: 'choice', choice: 'medium', confidence: 0.8 } },
      usage: { input_tokens: 15, output_tokens: 0 } }
  end

  include_context 'with CRM AI account key encryption'

  before do
    create(:crm_ai_setting, :with_openrouter_key, account: conversation.account)
    stub_request(:post, endpoint).to_return(status: 200, body: response.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  it 'records the classifier request as a Jev generation without changing its answer' do
    span = instance_double(OpenTelemetry::Trace::Span, set_attribute: nil)
    tracer = instance_double(OpenTelemetry::Trace::Tracer)
    allow(ChatwootApp).to receive(:otel_enabled?).and_return(true)
    allow(OpentelemetryConfig).to receive(:tracer).and_return(tracer)
    allow(tracer).to receive(:in_span).and_yield(span)

    result = described_class.new(conversation: conversation).priority

    expect(result).to eq(priority: 'medium', confidence: 0.8)
    expect(tracer).to have_received(:in_span).with('llm.jev.captain_classifier', kind: :client)
    expect(span).to have_received(:set_attribute).with('langfuse.session.id', "#{conversation.account_id}_#{conversation.display_id}")
    expect(span).to have_received(:set_attribute).with('gen_ai.usage.input_tokens', 15)
    expect(WebMock).to have_requested(:post, endpoint).with { |request|
      JSON.parse(request.body)['model'] == 'typesafe/jev-1.14'
    }.once
  end

  it 'preserves the classifier error on an unsuccessful Jev response' do
    stub_request(:post, endpoint).to_return(status: 401, body: 'invalid key')

    expect { described_class.new(conversation: conversation).priority }
      .to raise_error(described_class::Error, 'Jev request failed with status 401: invalid key')
    expect(WebMock).to have_requested(:post, endpoint).once
  end

  it 'raises KeyMissing without calling OpenRouter when the account has no OpenRouter key' do
    CrmAiSetting.where(account_id: conversation.account_id).delete_all

    expect { described_class.new(conversation: conversation).priority }.to raise_error(described_class::KeyMissing)
    expect(a_request(:post, endpoint)).not_to have_been_made
  end
end
