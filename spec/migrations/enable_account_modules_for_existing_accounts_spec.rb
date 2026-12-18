# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261217235500_enable_account_modules_for_existing_accounts')

RSpec.describe EnableAccountModulesForExistingAccounts do
  let!(:account) { create(:account) }
  let!(:other_account) { create(:account) }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.migrate(direction) }
  end

  it 'lists the fork modules that start on (meta_capi stays off)' do
    expect(AccountModules::DEFAULT_ON).to include(*described_class::MODULES)
    expect(described_class::MODULES).not_to include('meta_capi')
  end

  it 'turns every module on for existing accounts, keeps the other flags and can run again' do
    account.disable_features!(*described_class::MODULES)
    account.enable_features!('channel_email')
    account.disable_features!('help_center')
    other_account.disable_features!('crm_ads')

    migrate(:up)

    described_class::MODULES.each do |name|
      expect(account.reload.feature_enabled?(name)).to be(true)
      expect(other_account.reload.feature_enabled?(name)).to be(true)
    end
    expect(account.feature_enabled?('channel_email')).to be(true)
    expect(account.feature_enabled?('help_center')).to be(false)

    expect { migrate(:up) }.not_to(change { account.reload.attributes.slice('feature_flags', 'feature_flags_ext_1') })
  end

  it 'leaves the accounts as they are on rollback' do
    migrate(:up)
    account.disable_features!('support_cases')

    migrate(:down)

    expect(account.reload.feature_enabled?('support_cases')).to be(false)
    expect(account.feature_enabled?('crm_funnels')).to be(true)
  end
end
