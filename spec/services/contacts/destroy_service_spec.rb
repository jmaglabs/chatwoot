require 'rails_helper'

RSpec.describe Contacts::DestroyService do
  let(:contact) { create(:contact) }

  it 'deletes the contact' do
    described_class.new(contact).perform
    expect(Contact.exists?(contact.id)).to be(false)
  end

  it 'keeps a contact who is online' do
    allow(OnlineStatusTracker).to receive(:get_presence).and_return(true)
    expect { described_class.new(contact).perform }.to raise_error(described_class::ContactOnline)
    expect(Contact.exists?(contact.id)).to be(true)
  end
end
