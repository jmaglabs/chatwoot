require 'rails_helper'

RSpec.describe Crm::AdSpend::SyncJob do
  let(:ad_account) { create(:crm_ad_account) }

  def stub_sync(outcome)
    allow(Crm::AdSpend::Sync).to receive(:new).and_return(instance_double(Crm::AdSpend::Sync, perform: outcome))
  end

  it 'goes on right away when it ran out of time' do
    stub_sync(:more)
    expect { described_class.perform_now(ad_account.id) }.to have_enqueued_job(described_class).with(ad_account.id)
  end

  it 'goes on when the platform allows' do
    freeze_time
    ad_account.update!(retry_at: 10.minutes.from_now)
    stub_sync(:waiting)
    expect { described_class.perform_now(ad_account.id) }.to have_enqueued_job(described_class).at(10.minutes.from_now + 5.seconds)
  end

  it 'does not queue itself again otherwise' do
    %i[done skipped stopped failed].each do |outcome|
      stub_sync(outcome)
      expect { described_class.perform_now(ad_account.id) }.not_to have_enqueued_job(described_class)
    end
  end

  it 'does nothing while another reading of the same ad account runs' do
    stub_sync(:done)
    Redis::LockManager.new.with_lock("CRM_AD_SPEND_SYNC::#{ad_account.id}", 1.minute) { described_class.perform_now(ad_account.id) }

    expect(Crm::AdSpend::Sync).not_to have_received(:new)
  end
end
