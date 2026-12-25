require 'rails_helper'

RSpec.describe Crm::ContactLabel do
  let(:account) { create(:account) }

  it 'keeps a real name' do
    expect(described_class.for(build(:contact, account: account, name: '[TESTE] Maria'))).to eq('[TESTE] Maria')
  end

  it 'turns a raw WhatsApp id into the phone, formatted for Brazil' do
    contact = build(:contact, account: account, name: '5521999990000@c.us', phone_number: nil)

    expect(described_class.for(contact)).to eq('(21) 99999-0000')
  end

  it 'prefers the phone saved in the contact and formats other countries' do
    contact = build(:contact, account: account, name: '14155550100', phone_number: '+14155550100')

    expect(described_class.for(contact)).to eq('+1 415-555-0100')
  end

  it 'never shows a WhatsApp lid as a phone' do
    contact = build(:contact, account: account, name: '123456789012345@lid', phone_number: nil)

    expect(described_class.for(contact)).to be_nil
    expect(described_class.for(nil)).to be_nil
  end
end
