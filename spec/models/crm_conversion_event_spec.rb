require 'rails_helper'

RSpec.describe CrmConversionEvent do
  include_context 'with the Meta CAPI module on'

  let(:account) { create(:account) }
  let(:attributes) do
    { account_id: account.id, meta_event: 'LeadSubmitted', event_id: "cw-#{account.id}-clk-7-LeadSubmitted",
      event_time: 1.hour.ago, ctwa_clid: 'FAKE-CLID-123' }
  end

  describe '.record' do
    it 'saves a pending event and queues its sending' do
      event = nil

      expect { event = described_class.record(attributes) }.to have_enqueued_job(MetaCapi::SendJob)

      expect(event).to have_attributes(status: 'pending', attempts: 0, match_type: 'ctwa_clid')
    end

    it 'keeps one event per event_id in the account' do
      described_class.record(attributes)

      expect(described_class.record(attributes)).to be_nil
      expect(described_class.where(account_id: account.id).count).to eq(1)
    end

    it 'does not queue an event saved as skipped' do
      expect { described_class.record(attributes.merge(status: 'skipped', skip_reason: 'no_click')) }
        .not_to have_enqueued_job(MetaCapi::SendJob)
    end
  end

  describe '#manual_retry_allowed?' do
    it 'allows failed events and fixable skips younger than 6 days' do
      expect(build(:crm_conversion_event, status: 'failed')).to be_manual_retry_allowed
      expect(build(:crm_conversion_event, status: 'skipped', skip_reason: 'no_dataset')).to be_manual_retry_allowed
    end

    it 'refuses sent events, skips without a click and old events' do
      expect(build(:crm_conversion_event, status: 'sent')).not_to be_manual_retry_allowed
      expect(build(:crm_conversion_event, status: 'skipped', skip_reason: 'no_click')).not_to be_manual_retry_allowed
      expect(build(:crm_conversion_event, status: 'failed', event_time: 6.days.ago - 1.minute)).not_to be_manual_retry_allowed
    end
  end

  describe '.summary_for' do
    it 'counts the last 24 hours and the waiting events' do
      create(:crm_conversion_event, account: account, status: 'sent', sent_at: 2.hours.ago)
      create(:crm_conversion_event, account: account, status: 'failed')
      create(:crm_conversion_event, account: account, status: 'pending')
      create(:crm_conversion_event, account: account, status: 'sent', created_at: 2.days.ago, sent_at: 2.days.ago)

      summary = described_class.summary_for(account.id)

      expect(summary).to include(sent_24h: 1, failed_24h: 1, waiting: 1)
      expect(summary[:last_sent_at]).to be_within(1.second).of(2.hours.ago)
    end
  end
end
