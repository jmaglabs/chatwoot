require 'rails_helper'

RSpec.describe CustomRole do
  let(:account) { create(:account) }

  def role(**attributes)
    build(:custom_role, account: account, **attributes)
  end

  describe 'validations' do
    it 'needs a name that no other role of the account has, whatever the case' do
      create(:custom_role, account: account, name: 'Vendas')

      expect(role(name: ' ')).not_to be_valid
      expect(role(name: ' vendas ')).not_to be_valid
      expect(build(:custom_role, account: create(:account), name: 'Vendas')).to be_valid
    end

    it 'needs exactly one conversation level' do
      expect(role(permissions: ['contact_view'])).not_to be_valid
      expect(role(permissions: %w[conversation_manage conversation_participating_manage])).not_to be_valid
      expect(role(permissions: ['conversation_participating_manage'])).to be_valid
    end

    it 'refuses a permission that does not exist' do
      expect(role(permissions: %w[conversation_manage administrator])).not_to be_valid
    end

    it 'drops the contact list permissions without the contact list' do
      custom_role = role(permissions: %w[conversation_manage contact_edit contact_delete contact_export])
      custom_role.validate

      expect(custom_role.permissions).to eq(%w[conversation_manage contact_edit])
    end

    it 'drops the CRM actions without the CRM' do
      custom_role = role(permissions: %w[conversation_manage crm_edit crm_delete crm_all_funnels report_manage])
      custom_role.validate

      expect(custom_role.permissions).to eq(%w[conversation_manage report_manage])
    end

    it 'drops campaigns without the contact list and automations without every conversation' do
      custom_role = role(permissions: %w[conversation_participating_manage campaign_manage automation_manage label_manage])
      custom_role.validate

      expect(custom_role.permissions).to eq(%w[conversation_participating_manage label_manage])
    end

    it 'keeps the areas the fixed Agent role does not manage out of it' do
      expect(CustomRole::AGENT_PERMISSIONS & CustomRole::MANAGE_PERMISSIONS).to be_empty
      expect(CustomRole::PERMISSIONS).to include(*CustomRole::MANAGE_PERMISSIONS)
    end

    it 'stops at the limit of roles of the account' do
      stub_const('CustomRole::MAX_PER_ACCOUNT', 1)
      create(:custom_role, account: account)

      expect(role).not_to be_valid
    end
  end

  it 'tells the open screens of its people when the permissions change' do
    custom_role = create(:custom_role, account: account)
    agent = create(:user, account: account)
    agent.account_users.first.update!(custom_role: custom_role)
    allow(ActionCable.server).to receive(:broadcast)

    custom_role.update!(permissions: ['conversation_participating_manage'])

    expect(ActionCable.server).to have_received(:broadcast)
      .with(agent.pubsub_token, { event: 'account_user.access_changed', data: { account_id: account.id } })
  end
end
