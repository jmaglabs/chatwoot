require 'rails_helper'

RSpec.describe CrmContactOwner do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account) }

  it 'needs a contact and a person of the account, one owner per contact' do
    owner = described_class.new(account: account, contact: create(:contact), user: create(:user))

    expect(owner).not_to be_valid
    expect(owner.errors.attribute_names).to contain_exactly(:contact_id, :user_id)

    create(:crm_contact_owner, account: account, contact: contact)
    expect(build(:crm_contact_owner, account: account, contact: contact)).not_to be_valid
  end
end
