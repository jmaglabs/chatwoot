require 'rails_helper'

RSpec.describe ContactBlacklist do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza', phone_number: '+5511987654321', email: 'ana@example.com') }

  def recreated(**)
    create(:contact, account: account, email: nil, phone_number: nil, **)
  end

  describe '.add! and .remove!' do
    it 'puts the contact in, once, and takes it out', :aggregate_failures do
      expect(described_class.blocked?(contact)).to be(false)

      entry = described_class.add!(contact, reason: 'Pediu por telefone', created_by: agent)

      expect(described_class.add!(contact, reason: 'Outro')).to eq(entry)
      expect(described_class.entry_for(contact)).to have_attributes(reason: 'Pediu por telefone', created_by: agent)
      expect(described_class.remove!(contact)).to be(true)
      expect(described_class.blocked?(contact)).to be(false)
      expect(described_class.remove!(contact)).to be(false)
      expect(ContactBlacklistIdentity.count).to eq(0)
    end

    it 'stays inside the account' do
      described_class.add!(contact)

      expect(described_class.blocked?(create(:contact, phone_number: contact.phone_number, email: contact.email))).to be(false)
    end

    it 'keeps no phone or email, only hashes' do
      described_class.add!(contact)

      expect(ContactBlacklistIdentity.pluck(:digest)).to all(match(/\A\h{64}\z/))
    end

    it 'does not change who is muted by Bloquear, and the other way round', :aggregate_failures do
      described_class.add!(contact)
      expect(contact.reload.blocked).to be(false)

      expect(described_class.blocked?(create(:contact, account: account, blocked: true))).to be(false)
    end

    it 'frees one contact without freeing another one that shares the phone', :aggregate_failures do
      described_class.add!(contact)
      same_email = recreated(email: 'bia@example.com')
      create(:contact_inbox, contact: same_email, source_id: '5511987654321',
                             inbox: create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox)
      expect(described_class.blocked?(same_email)).to be(true)

      described_class.remove!(same_email)

      expect(described_class.blocked?(same_email)).to be(false)
      expect(described_class.blocked?(contact)).to be(true)
    end
  end

  describe 'the same person in another contact' do
    before { described_class.add!(contact, reason: 'Pediu para parar') }

    it 'stays blocked after the contact is deleted and created again', :aggregate_failures do
      contact.destroy!
      entry = ContactBlacklistEntry.last
      expect(entry).to have_attributes(contact_id: nil, reason: nil)

      again = recreated(phone_number: '+5511987654321')

      expect(described_class.blocked?(again)).to be(true)
      expect(entry.reload.contact).to eq(again)
    end

    it 'recognizes the email in any case, and the mobile without the ninth digit', :aggregate_failures do
      contact.destroy!

      expect(described_class.blocked?(recreated(email: 'ANA@Example.com'))).to be(true)
      expect(described_class.address_blocked?(account, phone: '+551187654321')).to be(true)
      expect(described_class.address_blocked?(account, phone: '+5511900000000')).to be(false)
    end

    it 'stays blocked by the old phone and by the new one after an edit', :aggregate_failures do
      contact.update!(phone_number: '+5521911112222')

      expect(described_class.address_blocked?(account, phone: '+5511987654321')).to be(true)
      expect(described_class.address_blocked?(account, phone: '+5521911112222')).to be(true)
    end

    it 'finds the emails of the blacklist among many' do
      emails = ['Ana <ana@example.com>', 'outra@example.com', 'sem formato <']

      expect(described_class.blocked_emails(account, emails)).to eq(['ana@example.com'])
    end
  end

  describe 'merging contacts' do
    let(:other) { create(:contact, account: account, email: 'outro@example.com', phone_number: '+5521933334444') }

    it 'keeps the blacklist of the contact that goes away', :aggregate_failures do
      described_class.add!(contact, reason: 'Pediu', created_by: agent)

      ContactMergeAction.new(account: account, base_contact: other, mergee_contact: contact).perform

      expect(described_class.entry_for(other.reload)).to have_attributes(contact: other, reason: 'Pediu', created_by: agent)
      expect(ContactBlacklistEntry.count).to eq(1)
      expect(described_class.address_blocked?(account, phone: '+5511987654321')).to be(true)
    end

    it 'keeps the blacklist of the contact that stays, and learns the other addresses', :aggregate_failures do
      described_class.add!(other)

      ContactMergeAction.new(account: account, base_contact: other, mergee_contact: contact).perform

      expect(described_class.blocked?(other.reload)).to be(true)
      expect(described_class.address_blocked?(account, phone: '+5511987654321')).to be(true)
    end
  end

  describe 'anonymization (LGPD)' do
    it 'keeps the person blocked and hides what was written about them', :aggregate_failures do
      described_class.add!(contact, reason: 'Ana Souza reclamou')

      Lgpd::ContactAnonymizer.new(contact).perform

      expect(described_class.blocked?(contact.reload)).to be(true)
      expect(ContactBlacklistEntry.last.reason).not_to include('Ana')
      expect(described_class.blocked?(recreated(phone_number: '+5511987654321'))).to be(true)
    end
  end
end
