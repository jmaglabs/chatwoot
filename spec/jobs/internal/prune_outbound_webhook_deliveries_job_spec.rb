require 'rails_helper'

RSpec.describe Internal::PruneOutboundWebhookDeliveriesJob do
  it 'runs on the scheduled jobs queue' do
    expect { described_class.perform_later }.to have_enqueued_job(described_class).on_queue('scheduled_jobs')
  end

  it 'deletes deliveries older than 30 days and keeps the recent ones' do
    OutboundWebhookDelivery.create!(delivery_id: 'old-delivery', kind: 'account_webhook', created_at: 31.days.ago, updated_at: 31.days.ago)
    OutboundWebhookDelivery.create!(delivery_id: 'recent-delivery', kind: 'account_webhook', created_at: 29.days.ago)

    described_class.perform_now

    expect(OutboundWebhookDelivery.pluck(:delivery_id)).to eq(['recent-delivery'])
  end
end
