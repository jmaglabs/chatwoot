require 'rails_helper'

RSpec.describe Whatsapp::WebhookActivity do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:activity) { described_class.new(channel) }

  before { Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: channel.id)) }

  it 'starts empty' do
    expect(activity.read).to eq(last_event: nil, last_failure: nil)
  end

  it 'keeps the last accepted webhook and the last refusal, with an expiry' do
    activity.record_accepted('messages', signed: false)
    activity.record_refused('invalid_signature', 'statuses')

    expect(activity.read[:last_event]).to include(field: 'messages', signed: false)
    expect(activity.read[:last_failure]).to include(reason: 'invalid_signature', field: 'statuses')
    expect(Redis::Alfred.ttl(format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: channel.id))).to be > 29.days.to_i
  end

  it 'ignores reasons that are not about this inbox' do
    activity.record_refused('unknown_number', 'messages')

    expect(activity.read[:last_failure]).to be_nil
  end

  it 'never breaks the webhook when Redis fails' do
    allow(Redis::Alfred).to receive(:pipelined).and_raise(Redis::BaseError)
    allow(Redis::Alfred).to receive(:hmget).and_raise(Redis::BaseError)

    expect { activity.record_accepted('messages') }.not_to raise_error
    expect(activity.read).to eq(last_event: nil, last_failure: nil)
  end
end
