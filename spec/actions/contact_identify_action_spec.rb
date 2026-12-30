require 'rails_helper'

describe ContactIdentifyAction do
  subject(:contact_identify) { described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform }

  let!(:account) { create(:account) }
  let(:custom_attributes) { { test: 'test', test1: 'test1' } }
  let!(:contact) { create(:contact, account: account, custom_attributes: custom_attributes) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: create(:inbox, account: account)) }
  let(:params) do
    { name: 'test', identifier: 'test_id', additional_attributes: { location: 'Bengaulru', company_name: 'Meta' },
      custom_attributes: { test: 'new test', test2: 'test2' } }
  end

  describe '#perform' do
    it 'updates the contact' do
      expect(Avatar::AvatarFromUrlJob).not_to receive(:perform_later).with(contact, params[:avatar_url])
      contact_identify
      expect(contact.reload.name).to eq 'test'
      # custom attributes are merged properly without overwriting existing ones
      expect(contact.custom_attributes).to eq({ 'test' => 'new test', 'test1' => 'test1', 'test2' => 'test2' })
      expect(contact.additional_attributes).to eq({ 'company_name' => 'Meta', 'location' => 'Bengaulru' })
      expect(contact.reload.identifier).to eq 'test_id'
    end

    it 'will not call avatar job if avatar is already attached' do
      contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      expect(Avatar::AvatarFromUrlJob).not_to receive(:perform_later).with(contact, params[:avatar_url])
      contact_identify
    end

    it 'merge deeply nested additional attributes' do
      create(:contact, account: account, identifier: '', email: 'test@test.com',
                       additional_attributes: { location: 'Bengaulru', company_name: 'Meta', social_profiles: { linkedin: 'saras' } })
      params = { email: 'test@test.com', additional_attributes: { social_profiles: { twitter: 'saras' } } }
      result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
      expect(result.additional_attributes['social_profiles']).to eq({ 'linkedin' => 'saras', 'twitter' => 'saras' })
    end

    it 'enqueues avatar job when valid avatar url parameter is passed' do
      params = { name: 'test', avatar_url: 'https://chatwoot-assets.local/sample.png' }
      expect(Avatar::AvatarFromUrlJob).to receive(:perform_later).with(contact, params[:avatar_url]).once
      described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
    end

    it 'does not enqueue avatar job when invalid avatar url parameter is passed' do
      params = { name: 'test', avatar_url: 'invalid-url' }
      expect(Avatar::AvatarFromUrlJob).not_to receive(:perform_later)
      described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
    end

    context 'when a site visitor uses the identifier of an existing contact' do
      let(:widget_inbox) { create(:channel_widget, account: account).inbox }
      let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: widget_inbox) }
      let!(:owner) { create(:contact, account: account, identifier: 'test_id', email: 'owner@test.com', name: 'Owner') }
      let(:params) { { identifier: 'test_id', email: 'owner@test.com', name: 'Visitor' } }

      def identify(proven: false)
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, identity_proven: proven,
                            discard_invalid_attrs: true).perform
      end

      # Who the session belongs to afterwards, what was written on it, and the other contact.
      def outcome
        result = identify.reload
        [result.id, contact_inbox.reload.contact_id, result.identifier, owner.reload.name]
      end

      it 'stays apart from a contact who talks by another channel' do
        create(:contact_inbox, contact: owner, inbox: create(:inbox, account: account, channel: create(:channel_api, account: account)))

        expect(outcome).to eq([contact.id, contact.id, nil, 'Owner'])
      end

      it 'stays apart from a contact that never talked here, as an imported one' do
        expect(outcome).to eq([contact.id, contact.id, nil, 'Owner'])
      end

      it 'stays apart from a contact with a verified session' do
        create(:contact_inbox, contact: owner, inbox: widget_inbox, hmac_verified: true)

        expect(outcome).to eq([contact.id, contact.id, nil, 'Owner'])
      end

      it 'joins it with the proof of the identity' do
        create(:contact_inbox, contact: owner, inbox: widget_inbox, hmac_verified: true)

        expect(identify(proven: true).id).to eq(owner.id)
      end

      it 'joins a contact known only by the site chat without proof, as before' do
        create(:contact_inbox, contact: owner, inbox: widget_inbox)

        expect(identify.id).to eq(owner.id)
      end
    end

    # Crm::Ai::PersonProof
    context 'when the details may be of another person' do
      let(:params) { { email: 'test@test.com' } }

      it 'remembers a new email, and nothing when none came', :aggregate_failures do
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: { name: 'Ana' }).perform
        expect(contact.reload.typed_link_at).to be_nil

        contact_identify
        expect(contact.reload.typed_link_at).to be_within(1.minute).of(Time.current)
      end

      it 'marks the contact an email joined, even from a verified session' do
        contact_inbox.update!(hmac_verified: true)
        create(:contact, account: account, email: 'test@test.com')

        expect(contact_identify.typed_link_at).to eq(Crm::Ai::PersonProof::ALWAYS)
      end

      it 'marks the contact an identifier joined, unless the only session proved it', :aggregate_failures do
        join = lambda do |verified, others|
          existing = create(:contact, account: account, identifier: "id-#{verified}-#{others}")
          create(:contact_inbox, contact: existing, inbox: contact_inbox.inbox) unless verified
          visitor = create(:contact, account: account)
          session = create(:contact_inbox, contact: visitor, inbox: contact_inbox.inbox, hmac_verified: verified)
          create_list(:contact_inbox, others, contact: visitor, inbox: contact_inbox.inbox)
          described_class.new(contact: visitor, contact_inbox: session, params: { identifier: existing.identifier },
                              identity_proven: verified).perform.typed_link_at
        end

        expect(join.call(true, 0)).to be_nil
        expect(join.call(false, 0)).to eq(Crm::Ai::PersonProof::ALWAYS)
        expect(join.call(true, 1)).to eq(Crm::Ai::PersonProof::ALWAYS)
      end
    end

    context 'when contact with same identifier exists' do
      it 'merges the current contact to identified contact' do
        existing_identified_contact = create(:contact, account: account, identifier: 'test_id')
        create(:contact_inbox, contact: existing_identified_contact, inbox: contact_inbox.inbox)
        result = contact_identify
        expect(result.id).to eq existing_identified_contact.id
        expect(result.name).to eq params[:name]
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when contact with same email exists' do
      it 'merges the current contact to email contact' do
        existing_email_contact = create(:contact, account: account, email: 'test@test.com', name: 'old name')
        params = { name: 'new name', email: 'test@test.com' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq existing_email_contact.id
        expect(result.name).to eq 'new name'
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'will not merge the current contact to email contact if identifier of email contact is different' do
        existing_email_contact = create(:contact, account: account, identifier: '1', email: 'test@test.com')
        params = { identifier: '2', email: 'test@test.com' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).not_to eq existing_email_contact.id
        expect(result.identifier).to eq params[:identifier]
        expect(result.email).to be_nil
      end
    end

    context 'when contact with same phone_number exists' do
      it 'merges the current contact to phone_number contact' do
        existing_phone_number_contact = create(:contact, account: account, phone_number: '+919999888877')
        params = { phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq existing_phone_number_contact.id
        expect(result.name).to eq existing_phone_number_contact.name
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'will not merge the current contact to phone contact if identifier of phone contact is different' do
        existing_phone_number_contact = create(:contact, account: account, identifier: '1', phone_number: '+919999888877')
        params = { identifier: '2', phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).not_to eq existing_phone_number_contact.id
        expect(result.identifier).to eq params[:identifier]
        expect(result.email).to be_nil
      end

      it 'will not overide the phone contacts email when params contains different email' do
        existing_phone_number_contact = create(:contact, account: account, email: '1@test.com', phone_number: '+919999888877')
        params = { email: '2@test.com', phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).not_to eq existing_phone_number_contact.id
        expect(result.email).to eq params[:email]
        expect(result.phone_number).to be_nil
      end
    end

    context 'when a request without an identifier matches an identified contact' do
      it 'merges into the identified contact via a matching email' do
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com', name: 'Customer')
        params = { email: 'customer@test.com', name: 'New name' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq identified_contact.id
        expect(identified_contact.reload.name).to eq 'New name'
      end

      it 'merges into the identified contact via a matching phone_number' do
        identified_contact = create(:contact, account: account, identifier: 'customer-1', phone_number: '+919999888877')
        params = { phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq identified_contact.id
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'does not merge into the identified contact on an inbox that requires identity validation' do
        contact_inbox.inbox.channel.update!(hmac_mandatory: true)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com', name: 'Customer')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com', name: 'Visitor' }).perform

        expect(result.id).to eq contact.id
        expect(result.email).to be_nil
        expect(identified_contact.reload.name).to eq 'Customer'
      end

      it 'does not merge a contact that has its own identifier into another identified contact' do
        contact.update!(identifier: 'visitor-1')
        contact_inbox.update!(hmac_verified: true)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com' }).perform

        expect(result.id).to eq contact.id
        expect(contact_inbox.reload.contact_id).to eq contact.id
        expect(identified_contact.reload).to be_present
      end

      it 'does not merge a verified session whose contact has no identifier' do
        contact_inbox.update!(hmac_verified: true)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com' }).perform

        expect(result.id).to eq contact.id
        expect(contact_inbox.reload.contact_id).to eq contact.id
        expect(identified_contact.reload).to be_present
      end
    end

    context 'when contacts with blank identifiers exist and identify action is called with blank identifier' do
      it 'updates the attributes of contact passed in to identify action' do
        create(:contact, account: account, identifier: '')
        params = { identifier: '', name: 'new name' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq contact.id
        expect(result.name).to eq 'new name'
      end
    end

    context 'when retain_original_contact_name is set to true' do
      it 'will not update the name of the existing contact' do
        existing_email_contact = create(:contact, account: account, name: 'old name', email: 'test@test.com')
        params = { email: 'test@test.com', name: 'new name' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, retain_original_contact_name: true).perform
        expect(result.id).to eq existing_email_contact.id
        expect(result.name).to eq 'old name'
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when discard_invalid_attrs is set to false' do
      it 'will not update the name of the existing contact' do
        params = { email: 'blah blah blah', name: 'new name' }
        expect do
          described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, retain_original_contact_name: true).perform
        end.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context 'when discard_invalid_attrs is set to true' do
      it 'will not update the name of the existing contact' do
        params = { phone_number: 'blahblah blah', name: 'new name' }
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, discard_invalid_attrs: true).perform
        expect(contact.reload.name).to eq 'new name'
        expect(contact.phone_number).to be_nil
      end

      it 'discards a phone number that has text prefixed to a valid number' do
        params = { phone_number: 'abc+12312312321', name: 'new name' }
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, discard_invalid_attrs: true).perform
        expect(contact.reload.name).to eq 'new name'
        expect(contact.phone_number).to be_nil
      end
    end

    context 'when params have not changed' do
      it 'skips save and does not issue an UPDATE query' do
        contact.update!(name: 'test', identifier: 'test_id', custom_attributes: { test: 'test', test1: 'test1' })
        params = { name: 'test', identifier: 'test_id', custom_attributes: { test: 'test', test1: 'test1' } }

        # any_instance is needed because merge lookup can reassign @contact to a different Ruby object
        expect_any_instance_of(Contact).not_to receive(:save!) # rubocop:disable RSpec/AnyInstance
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
      end

      it 'still enqueues avatar job even when attributes have not changed' do
        contact.update!(name: 'test')
        params = { name: 'test', avatar_url: 'https://chatwoot-assets.local/sample.png' }

        expect(Avatar::AvatarFromUrlJob).to receive(:perform_later).with(contact, params[:avatar_url]).once
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
      end
    end
  end
end
