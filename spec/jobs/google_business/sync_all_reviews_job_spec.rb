require 'rails_helper'

RSpec.describe GoogleBusiness::SyncAllReviewsJob do
  it 'reads only active accounts with a working login and a chosen profile' do
    chosen = create(:google_business_profile).google_business_connection
    create(:google_business_connection, :connected)
    create(:google_business_profile).google_business_connection.update!(token_status: 'invalid')
    create(:google_business_profile).account.update!(status: :suspended)

    expect { described_class.perform_now }.to have_enqueued_job(GoogleBusiness::SyncReviewsJob).once.with(chosen.id)
  end

  it 'reads one account at a time' do
    connection = create(:google_business_connection, :connected)
    allow(GoogleBusiness::ReviewSync).to receive(:new).and_call_original

    Redis::LockManager.new.with_lock("GOOGLE_BUSINESS_REVIEW_SYNC::#{connection.id}", 5.seconds) do
      expect { GoogleBusiness::SyncReviewsJob.perform_now(connection.id) }.to have_enqueued_job(GoogleBusiness::SyncReviewsJob).with(connection.id)
    end
    expect(GoogleBusiness::ReviewSync).not_to have_received(:new)

    GoogleBusiness::SyncReviewsJob.perform_now(connection.id, full: true)
    expect(GoogleBusiness::ReviewSync).to have_received(:new).with(connection, full: true)
  end
end
