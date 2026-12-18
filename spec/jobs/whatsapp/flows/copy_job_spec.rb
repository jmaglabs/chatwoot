require 'rails_helper'

RSpec.describe Whatsapp::Flows::CopyJob do
  let(:inbox) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox }
  let(:service) { instance_double(Whatsapp::Flows::SyncService, refresh: nil) }

  before { allow(Whatsapp::Flows::SyncService).to receive(:new).with(inbox).and_return(service) }

  it 'copies a Flow the inbox does not have' do
    described_class.perform_now(inbox, '900')
    expect(service).to have_received(:refresh).with('900')
  end

  it 'does nothing when the Flow was saved in the meantime' do
    create(:whatsapp_flow, inbox: inbox, flow_id: '900')
    described_class.perform_now(inbox, '900')
    expect(service).not_to have_received(:refresh)
  end

  it 'does nothing when the Flow was deleted in another inbox of the account', :aggregate_failures do
    sibling = create(:channel_whatsapp, account: inbox.account, provider: 'whatsapp_cloud', phone_number: '+5511900000077',
                                        sync_templates: false, validate_provider_config: false).inbox
    flow = create(:whatsapp_flow, inbox: sibling, flow_id: '900', removed_at: 1.minute.ago)
    described_class.perform_now(inbox, '900')
    expect(service).not_to have_received(:refresh)

    flow.update!(removed_at: nil)
    described_class.perform_now(inbox, '900')
    expect(service).to have_received(:refresh).with('900')
  end

  it 'gives up quietly when Meta refuses' do
    allow(service).to receive(:refresh).and_raise(Whatsapp::Flows::ApiClient::Error.new('no'))
    expect { described_class.perform_now(inbox, '900') }.not_to raise_error
  end
end
