# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261220120000_enable_account_resources_for_existing_accounts')

RSpec.describe EnableAccountResourcesForExistingAccounts do
  let!(:account) { create(:account) }
  let!(:other_account) { create(:account) }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.migrate(direction) }
  end

  it 'lists only resources that start on' do
    expect(AccountModules::DEFAULT_ON).to include(*described_class::RESOURCES)
    expect(described_class::RESOURCES.size).to eq(13)
  end

  it 'turns the new resources on, keeps core flags as they are and can run again' do
    account.disable_features!(*described_class::RESOURCES)
    account.disable_features!('reports', 'channel_email')
    other_account.disable_features!('channel_whatsapp_waha')

    migrate(:up)

    described_class::RESOURCES.each do |name|
      expect(account.reload.feature_enabled?(name)).to be(true)
      expect(other_account.reload.feature_enabled?(name)).to be(true)
    end
    expect(account.feature_enabled?('reports')).to be(false)
    expect(account.feature_enabled?('channel_email')).to be(false)
    expect(account.feature_enabled?('audit_logs')).to be(false)

    expect { migrate(:up) }.not_to(change { account.reload.attributes.slice('feature_flags', 'feature_flags_ext_1') })
  end

  it 'leaves the accounts as they are on rollback' do
    migrate(:up)
    account.disable_features!('webmail')

    migrate(:down)

    expect(account.reload.feature_enabled?('webmail')).to be(false)
    expect(account.feature_enabled?('inbox_hub')).to be(true)
  end
end
