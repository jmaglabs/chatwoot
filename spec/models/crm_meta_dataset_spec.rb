require 'rails_helper'

RSpec.describe CrmMetaDataset do
  let(:cloud_channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end

  it 'reads the WABA from the inbox, preferring the one confirmed by a webhook' do
    dataset = build(:crm_meta_dataset, inbox: cloud_channel.inbox)
    expect(dataset.waba_id).to eq('123456789')

    config = cloud_channel.provider_config.merge('messaging_account_id' => '987654321')
    cloud_channel.update_columns(provider_config: config) # rubocop:disable Rails/SkipsModelValidations
    expect(described_class.waba_id_for(cloud_channel.inbox.reload)).to eq('987654321')
  end

  it 'explains why an inbox cannot send' do
    waha = Inbox.new(channel: Channel::Whatsapp.new(provider: 'waha', provider_config: {}))
    dialog = Inbox.new(channel: Channel::Whatsapp.new(provider: 'default', provider_config: { 'api_key' => 'x' }))
    no_waba = Inbox.new(channel: Channel::Whatsapp.new(provider: 'whatsapp_cloud', provider_config: { 'api_key' => 'x' }))
    web = create(:inbox)

    expect(described_class.unsupported_reason(cloud_channel.inbox)).to be_nil
    expect(described_class.unsupported_reason(waha)).to eq('waha_unsupported')
    expect(described_class.unsupported_reason(dialog)).to eq('provider_unsupported')
    expect(described_class.unsupported_reason(no_waba)).to eq('no_waba')
    expect(described_class.unsupported_reason(web)).to eq('not_whatsapp')
  end

  it 'accepts only numeric Meta ids' do
    dataset = build(:crm_meta_dataset, inbox: cloud_channel.inbox, dataset_id: ' 123456789 ', page_id: '')
    expect(dataset).to be_valid
    expect(dataset).to have_attributes(dataset_id: '123456789', page_id: nil)

    dataset.dataset_id = 'abc'
    expect(dataset).not_to be_valid
  end

  it 'refuses an inbox of another account' do
    dataset = build(:crm_meta_dataset, inbox: cloud_channel.inbox, account: create(:account))

    expect(dataset).not_to be_valid
    expect(dataset.errors.attribute_names).to include(:inbox)
  end

  it 'is usable only when on, with a dataset and a supported inbox' do
    dataset = build(:crm_meta_dataset, inbox: cloud_channel.inbox)
    expect(dataset.usable?).to be(true)

    dataset.enabled = false
    expect(dataset.usable?).to be(false)
  end
end
