# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261218200000_remove_instance_ai_configs')

RSpec.describe RemoveInstanceAiConfigs do
  include_context 'with CRM AI account key encryption'

  def set_instance(name, value)
    InstallationConfig.find_or_initialize_by(name: name).update!(value: value)
  end

  def run_migration
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  before do
    set_instance('CAPTAIN_OPEN_AI_API_KEY', 'fixture-instance-openai-AAAA')
    set_instance('CAPTAIN_OPENROUTER_API_KEY', 'fixture-instance-router-BBBB')
    set_instance('CRM_TRIAGE_PROVIDER', 'openai')
    set_instance('ENABLE_ACCOUNT_SIGNUP', 'false')
  end

  context 'when account 1 exists' do
    let!(:account) { create(:account, id: Crm::Ai::InstanceKeysCopy::TARGET_ACCOUNT_ID) }

    it 'deletes the AI values of the instance and keeps the other settings' do
      run_migration

      expect(InstallationConfig.where(name: described_class::NAMES)).to be_empty
      expect(InstallationConfig.find_by(name: 'ENABLE_ACCOUNT_SIGNUP')).to be_present
    end

    it 'copies the keys to account 1 before deleting them' do
      run_migration

      expect(CrmAiSetting.find_by!(account_id: account.id)).to have_attributes(
        api_key: 'fixture-instance-openai-AAAA', openrouter_api_key: 'fixture-instance-router-BBBB'
      )
    end

    it 'keeps the keys account 1 already saved' do
      create(:crm_ai_setting, :with_api_key, :with_openrouter_key, account: account)

      run_migration

      expect(CrmAiSetting.find_by!(account_id: account.id)).to have_attributes(
        api_key: 'fixture-provider-key', openrouter_api_key: 'fixture-openrouter-key'
      )
      expect(InstallationConfig.where(name: described_class::NAMES)).to be_empty
    end
  end

  it 'keeps the values when account 1 does not exist' do
    create(:account, id: Crm::Ai::InstanceKeysCopy::TARGET_ACCOUNT_ID + 1000)

    run_migration

    expect(InstallationConfig.where(name: described_class::NAMES).count).to eq(3)
  end
end
