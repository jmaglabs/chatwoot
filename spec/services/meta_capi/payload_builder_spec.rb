require 'rails_helper'

RSpec.describe MetaCapi::PayloadBuilder do
  let(:connection) { build(:crm_meta_connection, currency: 'BRL') }
  let(:event) { build(:crm_conversion_event, meta_event: 'Purchase', event_id: 'cw-1-task-9-Purchase', value: 199.9) }

  def build_payload
    described_class.new(event: event, connection: connection, waba_id: 123_456_789).build
  end

  it 'adds the sale value with the account currency' do
    expect(build_payload[:custom_data]).to eq(value: 199.9, currency: 'BRL')
  end

  it 'prefers the currency of the event' do
    event.currency = 'usd'

    expect(build_payload[:custom_data][:currency]).to eq('USD')
  end

  it 'sends only ids: no phone, e-mail or name' do
    payload = build_payload

    expect(payload[:user_data]).to eq(whatsapp_business_account_id: '123456789', ctwa_clid: 'FAKE-CLID-123')
    expect(payload.keys).to contain_exactly(:event_name, :event_time, :event_id, :action_source, :messaging_channel, :user_data, :custom_data)
  end

  it 'leaves out custom_data without a value' do
    event.assign_attributes(meta_event: 'LeadSubmitted', value: nil)

    expect(build_payload).not_to have_key(:custom_data)
  end

  it 'adds Limited Data Use when the account turned it on' do
    connection.ldu_enabled = true

    expect(build_payload).to include(data_processing_options: ['LDU'], data_processing_options_country: 0,
                                     data_processing_options_state: 0)
  end
end
