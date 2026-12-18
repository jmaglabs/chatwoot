require 'rails_helper'

RSpec.describe Crm::AdSpend::SyncAllJob do
  it 'queues only the chosen ad accounts of accounts with the Ads module on' do
    chosen = create(:crm_ad_account)
    create(:crm_ad_account, enabled: false)
    create(:crm_ad_account).account.disable_features!('crm_ads')

    expect { described_class.perform_now }.to have_enqueued_job(Crm::AdSpend::SyncJob).exactly(:once).with(chosen.id)
  end

  it 'queues nothing for an installation where nobody chose one' do
    create(:crm_meta_connection, :configured)

    expect { described_class.perform_now }.not_to have_enqueued_job(Crm::AdSpend::SyncJob)
  end
end
