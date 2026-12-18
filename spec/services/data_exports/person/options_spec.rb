require 'rails_helper'

RSpec.describe DataExports::Person::Options do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, :with_email, account: account) }

  def stored(**options)
    described_class.new(account: account, options: options.stringify_keys).stored_options
  end

  it 'stores only the contact ID and the choices, with internal notes on by default' do
    expect(stored(contact_id: contact.id, data_type: 'person', time_zone: 'America/Sao_Paulo'))
      .to eq('contact_id' => contact.id, 'include_internal' => true, 'time_zone' => 'America/Sao_Paulo')
  end

  it 'turns the internal notes off and falls back to UTC', :aggregate_failures do
    options = stored(contact_id: contact.id.to_s, include_internal: false, time_zone: 'Nowhere')
    expect(options).to include('contact_id' => contact.id, 'include_internal' => false, 'time_zone' => 'UTC')
  end

  it 'rejects a missing contact, a contact of another account and unknown options', :aggregate_failures do
    expect { stored }.to raise_error(DataExports::InvalidOptions)
    expect { stored(contact_id: 'abc') }.to raise_error(DataExports::InvalidOptions)
    expect { stored(contact_id: create(:contact).id) }.to raise_error(DataExports::InvalidOptions)
    expect { stored(contact_id: contact.id, email: 'ana@example.com') }.to raise_error(DataExports::InvalidOptions, /email/)
  end
end
