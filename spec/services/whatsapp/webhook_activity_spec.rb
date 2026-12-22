require 'rails_helper'

RSpec.describe Whatsapp::WebhookActivity do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:activity) { described_class.new(channel) }

  before do
    Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: channel.id))
    Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_REFUSALS, channel_id: channel.id))
  end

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

  it 'keeps why the signature did not match and how many refusals came since the last accepted webhook' do
    activity.record_refused('invalid_signature', 'messages', detail: 'secret_mismatch')
    activity.record_refused('invalid_signature', 'messages', detail: 'secret_mismatch')

    expect(activity.read[:last_failure]).to include(detail: 'secret_mismatch', count: 2)

    activity.record_accepted('messages')
    activity.record_refused('invalid_signature', 'statuses', detail: 'signature_missing')
    expect(activity.read[:last_failure]).to include(detail: 'signature_missing', count: 1)
  end

  describe 'status of the last refusal' do
    it 'is current while nothing was accepted after it' do
      activity.record_accepted('messages')
      travel 1.minute do
        activity.record_refused('invalid_signature', 'messages', detail: 'secret_mismatch')
        expect(activity.read[:last_failure]).to include(status: 'current', recent_count: 1)
      end
    end

    it 'is resolved when a webhook was accepted after it (secret fixed)' do
      activity.record_accepted('messages')
      travel 1.minute do
        3.times { activity.record_refused('invalid_signature', 'messages', detail: 'secret_mismatch') }
      end
      travel 2.minutes do
        activity.record_accepted('messages')
        expect(activity.read[:last_failure]).to include(status: 'resolved', recent_count: 3)
      end
    end

    it 'is interleaved when refusals keep coming between accepted webhooks (another app, another secret)' do
      3.times do |index|
        travel((index * 2).minutes) do
          activity.record_accepted('messages')
          activity.record_refused('invalid_signature', 'messages', detail: 'secret_mismatch')
        end
      end
      travel 7.minutes do
        activity.record_accepted('statuses')
        expect(activity.read[:last_failure]).to include(status: 'interleaved', recent_count: 3)
      end
    end

    it 'counts only the refusals of the last 24 hours and is resolved again once they stop' do
      2.times do |index|
        travel((index * 2).minutes) do
          activity.record_accepted('messages')
          activity.record_refused('invalid_signature', 'messages')
        end
      end
      travel 25.hours do
        activity.record_accepted('messages')
        expect(activity.read[:last_failure]).to include(status: 'resolved', recent_count: 0)
      end
    end

    it 'counts a recent refusal saved before the 24-hour log existed' do
      activity.record_refused('invalid_signature', 'messages')
      Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_REFUSALS, channel_id: channel.id))

      expect(activity.read[:last_failure]).to include(status: 'current', recent_count: 1)
    end
  end

  it 'keeps only known details' do
    activity.record_refused('invalid_signature', 'messages', detail: 'sha256=abc')

    expect(activity.read[:last_failure]).not_to have_key(:detail)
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
