require 'rails_helper'

RSpec.describe AccountCrmSetup do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  describe '#crm_setup_status' do
    it 'is pending for an account with AI agents on and no agent yet' do
      expect(account.crm_setup_status).to eq('pending')
      expect(account).to be_crm_setup_pending
    end

    it 'is not needed once the account has an AI agent' do
      create(:crm_ai_agent, account: account)

      expect(account.crm_setup_status).to eq('not_needed')
    end

    it 'is not needed when the AI agents module is off' do
      account.disable_features!('ai_agents')

      expect(account.crm_setup_status).to eq('not_needed')
    end

    it 'keeps the answer of the administrator over everything else' do
      account.finish_crm_setup!('skipped', admin)
      account.disable_features!('ai_agents')

      expect(account.reload.crm_setup_status).to eq('skipped')
    end

    it 'ignores an unknown stored value' do
      account.update!(custom_attributes: { 'crm_setup' => { 'status' => 'whatever' } })

      expect(account.crm_setup_status).to eq('pending')
    end
  end

  describe '#finish_crm_setup!' do
    it 'stores who ended it and when, keeping the other attributes' do
      account.update!(custom_attributes: { 'onboarding_step' => 'account_details' })

      freeze_time do
        account.finish_crm_setup!('done', admin)

        stored = account.reload.custom_attributes
        expect(stored['onboarding_step']).to eq('account_details')
        expect(stored['crm_setup']).to eq('status' => 'done', 'at' => Time.current.iso8601, 'by' => admin.id)
      end
    end

    it 'refuses an unknown ending' do
      expect { account.finish_crm_setup!('pending', admin) }.to raise_error(ArgumentError)
      expect(account.reload.custom_attributes['crm_setup']).to be_nil
    end
  end
end
