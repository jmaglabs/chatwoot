require 'rails_helper'

RSpec.describe CrmContactOptOut do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }

  describe 'validations' do
    it 'accepts the known reasons only' do
      expect(build(:crm_contact_opt_out, contact: contact, reason: 'keyword')).to be_valid
      expect(build(:crm_contact_opt_out, contact: contact, reason: 'api')).to be_valid
      expect(build(:crm_contact_opt_out, contact: contact, reason: 'outro')).not_to be_valid
    end

    it 'keeps one opt-out per contact' do
      create(:crm_contact_opt_out, contact: contact)

      expect(build(:crm_contact_opt_out, contact: contact)).not_to be_valid
    end

    it 'refuses a contact of another account' do
      opt_out = build(:crm_contact_opt_out, contact: contact, account: create(:account))

      expect(opt_out).not_to be_valid
      expect(opt_out.errors[:contact_id]).to be_present
    end
  end

  describe '.mark!' do
    it 'marks the contact once and keeps the first reason' do
      first = described_class.mark!(contact, reason: 'manual', created_by: agent)
      second = described_class.mark!(contact, reason: 'keyword', keyword: 'SAIR')

      expect(first).to be_previously_new_record
      expect(second).to eq(first)
      expect(second).not_to be_previously_new_record
      expect(first.reload).to have_attributes(reason: 'manual', created_by: agent, account_id: account.id)
      expect(described_class.count).to eq(1)
    end

    it 'ignores a non-user author' do
      opt_out = described_class.mark!(contact, reason: 'api', created_by: create(:agent_bot))

      expect(opt_out.created_by).to be_nil
    end
  end

  describe '.opted_out? and .remove!' do
    it 'tells and removes the mark' do
      expect(described_class.opted_out?(contact)).to be(false)

      described_class.mark!(contact, reason: 'manual')
      expect(described_class.opted_out?(contact)).to be(true)
      expect(described_class.opted_out?(contact.id)).to be(true)
      expect(described_class.opted_out?(nil)).to be(false)

      expect(described_class.remove!(contact)).to be(true)
      expect(described_class.opted_out?(contact)).to be(false)
      expect(described_class.remove!(contact)).to be(false)
    end
  end

  describe 'lifecycle' do
    it 'is removed with the contact' do
      described_class.mark!(contact, reason: 'manual')

      expect { contact.destroy! }.to change(described_class, :count).by(-1)
    end

    it 'survives the deletion of its author and source message' do
      message = create(:message, account: account, message_type: :incoming, content: 'SAIR')
      opt_out = described_class.mark!(message.conversation.contact, reason: 'keyword', keyword: 'SAIR', source_message: message,
                                                                    created_by: agent)

      message.destroy!
      agent.destroy!

      expect(opt_out.reload).to have_attributes(source_message_id: nil, created_by_id: nil)
    end

    it 'moves to the remaining contact on merge when it has none' do
      mergee = create(:contact, account: account)
      described_class.mark!(mergee, reason: 'keyword', keyword: 'PARAR')

      ContactMergeAction.new(account: account, base_contact: contact, mergee_contact: mergee).perform

      expect(described_class.opted_out?(contact)).to be(true)
      expect(described_class.find_by(contact_id: contact.id).keyword).to eq('PARAR')
    end
  end
end
