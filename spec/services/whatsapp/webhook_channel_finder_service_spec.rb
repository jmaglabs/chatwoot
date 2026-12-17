require 'rails_helper'

RSpec.describe Whatsapp::WebhookChannelFinderService do
  let!(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: '+5521000000001',
                              sync_templates: false, validate_provider_config: false).tap do |record|
      record.update_column(:provider_config, record.provider_config.merge('phone_number_id' => '1001')) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  it 'finds the inbox by display number and phone_number_id' do
    expect(described_class.new(display_phone_number: '5521000000001', phone_number_id: '1001').perform).to eq(channel)
  end

  it 'falls back to the phone_number_id when the display number does not match' do
    expect(described_class.new(display_phone_number: '+55 21 0000-0000', phone_number_id: '1001').perform).to eq(channel)
    expect(described_class.new(display_phone_number: nil, phone_number_id: 1001).perform).to eq(channel)
  end

  it 'does not guess when two inboxes share the phone_number_id' do
    other = create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: '+5511000000002',
                                      sync_templates: false, validate_provider_config: false)
    other.update_column(:provider_config, other.provider_config.merge('phone_number_id' => '1001')) # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.new(display_phone_number: '999', phone_number_id: '1001').perform).to be_nil
    expect(described_class.new(display_phone_number: '5511000000002', phone_number_id: '1001').perform).to eq(other)
  end

  it 'returns nil for an unknown phone_number_id' do
    expect(described_class.new(display_phone_number: '5521000000001', phone_number_id: '9999').perform).to be_nil
  end
end
