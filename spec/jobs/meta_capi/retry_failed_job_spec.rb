require 'rails_helper'

RSpec.describe MetaCapi::RetryFailedJob do
  include_context 'with the Meta CAPI module on'

  let(:account) { create(:account) }

  it 'expires events too old for Meta' do
    old = create(:crm_conversion_event, account: account, status: 'failed', retryable: true, event_time: 7.days.ago)

    described_class.perform_now

    expect(old.reload.status).to eq('expired')
  end

  it 'puts stuck events back in the queue' do
    stuck = create(:crm_conversion_event, account: account, status: 'sending')
    stuck.update_columns(updated_at: 31.minutes.ago) # rubocop:disable Rails/SkipsModelValidations
    fresh = create(:crm_conversion_event, account: account, status: 'sending')

    expect { described_class.perform_now }.to have_enqueued_job(MetaCapi::SendJob).with(stuck.id).exactly(:once)

    expect(stuck.reload.status).to eq('pending')
    expect(fresh.reload.status).to eq('sending')
  end

  it 'sends again retryable failures after the job retries are over' do
    failed = create(:crm_conversion_event, account: account, status: 'failed', retryable: true)
    failed.update_columns(updated_at: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations
    recent = create(:crm_conversion_event, account: account, status: 'failed', retryable: true)
    final = create(:crm_conversion_event, account: account, status: 'failed', retryable: false)
    final.update_columns(updated_at: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations

    described_class.perform_now

    expect(MetaCapi::SendJob).to have_been_enqueued.with(failed.id)
    expect(MetaCapi::SendJob).not_to have_been_enqueued.with(recent.id)
    expect(MetaCapi::SendJob).not_to have_been_enqueued.with(final.id)
  end
end
