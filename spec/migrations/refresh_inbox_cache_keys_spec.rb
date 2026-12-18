# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261219110113_refresh_inbox_cache_keys')
require Rails.root.join('db/migrate/20261222100000_refresh_inbox_cache_keys_for_webhook_token')

[RefreshInboxCacheKeys, RefreshInboxCacheKeysForWebhookToken].each do |migration|
  RSpec.describe migration do
    let!(:accounts) { create_list(:account, 2) }

    def run_migration
      ActiveRecord::Migration.suppress_messages { described_class.new.up }
    end

    it 'bumps the inbox cache key of every account' do
      allow(Redis::Alfred).to receive(:setex).and_call_original

      run_migration

      accounts.each do |account|
        expect(Redis::Alfred).to have_received(:setex)
          .with("idb-cache-key-account-#{account.id}-inbox", anything, anything)
      end
    end

    it 'leaves the other cache keys alone' do
      allow(Redis::Alfred).to receive(:setex).and_call_original

      run_migration

      expect(Redis::Alfred).not_to have_received(:setex).with(a_string_ending_with('-label'), anything, anything)
    end
  end
end
