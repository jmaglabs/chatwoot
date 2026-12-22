require 'rails_helper'

RSpec.describe Crm::AiTeam::Prospector::Phone do
  let(:account) { create(:account) }

  it 'turns a Brazilian phone of Google Maps into the form of the contacts' do
    expect(described_class.e164('(21) 96677-7032')).to eq('+5521966777032')
    expect(described_class.e164('+55 21 2677-7032')).to eq('+552126777032')
    expect(described_class.e164('0800 777 1234')).to be_nil
    expect(described_class.e164('1234-5678')).to be_nil
  end

  it 'finds the same mobile with or without the ninth digit' do
    create(:contact, account: account, phone_number: '+552196677703')

    expect(described_class.existing?(account, '+5521996677703')).to be(true)
    expect(described_class.existing?(create(:account), '+5521996677703')).to be(false)
  end

  it 'knows the phones of the block list' do
    contact = create(:contact, account: account, phone_number: '+5521966777032')
    ContactBlacklist.add!(contact)
    contact.destroy!

    expect(described_class.blacklisted?(account, '+5521966777032')).to be(true)
    expect(described_class.blacklisted?(account, '+5521966777099')).to be(false)
  end
end
