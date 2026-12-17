require 'rails_helper'

RSpec.describe MetaCapi::TokenCheckJob do
  it 'checks only the accounts that saved a token and have the module on' do
    with_token = create(:crm_meta_connection, :configured)
    module_off = create(:crm_meta_connection, :configured)
    create(:crm_meta_connection)
    checked = []
    allow(MetaCapi::Gate).to receive(:module_on?) { |account| account.id != module_off.account_id }
    allow(MetaCapi::TokenCheck).to receive(:new) do |connection|
      checked << connection.id
      instance_double(MetaCapi::TokenCheck, perform: nil)
    end

    described_class.perform_now

    expect(checked).to eq([with_token.id])
  end

  it 'goes on to the next account when one check fails' do
    first = create(:crm_meta_connection, :configured)
    second = create(:crm_meta_connection, :configured)
    checked = []
    allow(MetaCapi::TokenCheck).to receive(:new) do |connection|
      checked << connection.id
      raise 'boom' if connection.id == first.id

      instance_double(MetaCapi::TokenCheck, perform: nil)
    end

    expect { described_class.perform_now }.not_to raise_error
    expect(checked).to contain_exactly(first.id, second.id)
  end
end
