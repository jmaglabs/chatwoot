require 'rails_helper'

RSpec.describe 'Outbound webhook logging', type: :job do
  let(:output) { StringIO.new }
  let(:logger) { ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(output)) }
  let(:url) { 'https://hooks.example.com/private-route?key=private-query' }
  let(:payload) { { event: 'message_created', content: 'private-body' } }

  before do
    allow(ActiveJob::Base).to receive(:logger).and_return(logger)
    allow(Rails).to receive(:logger).and_return(logger)
  end

  def expect_safe_log(job_class)
    expect(output.string).to include(job_class.name)
    expect(output.string).not_to match(/private-route|private-query|private-body|private-reason/)
  end

  it 'omits URL, body and remote text when a delivery fails' do
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError, '404 private-reason')

    WebhookJob.perform_now(url, payload)

    expect_safe_log(WebhookJob)
    expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'failed', http_status: 404)
  end

  it 'keeps the agent bot attempts without logging the payload' do
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError, '500 private-reason')

    perform_enqueued_jobs { AgentBots::WebhookJob.perform_later(url, payload, delivery_id: 'bot-test') }

    expect_safe_log(AgentBots::WebhookJob)
    expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'failed', attempts: 3)
  end

  it 'does not log the OpenBot body or network error text during retries' do
    webhook = create(:webhook, payload_format: :openbot, signing_secret: SecureRandom.hex(16))
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::FetchError, "private-reason #{url}")

    perform_enqueued_jobs { Webhooks::OpenbotDeliveryJob.perform_later(webhook.id, payload, 'openbot-test', Time.current.iso8601) }

    expect_safe_log(Webhooks::OpenbotDeliveryJob)
    expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'failed', attempts: 6)
  end
end
