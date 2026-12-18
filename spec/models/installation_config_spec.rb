# frozen_string_literal: true

require 'rails_helper'

RSpec.describe InstallationConfig do
  subject(:installation_config) { described_class.new(name: 'INSTALLATION_NAME') }

  it { is_expected.to validate_presence_of(:name) }

  it 'rejects an unsupported Instagram login method' do
    config = described_class.new(name: 'INSTAGRAM_LOGIN_METHOD', value: 'facebook_login')
    expect(config).not_to be_valid
    expect(config.errors[:value]).to be_present
  end

  describe 'global config cache' do
    let(:config_name) { 'CACHE_TEST_CONFIG' }
    let(:config) { create(:installation_config, name: config_name, value: 'original') }

    before { GlobalConfig.clear_cache }

    it 'replaces a cached miss when a setting is created' do
      expect(GlobalConfig.get_value(config_name)).to be_nil

      config

      expect(GlobalConfig.get_value(config_name)).to eq('original')
    end

    it 'invalidates a value change after commit even when a later save only updates the lock' do
      expect(GlobalConfig.get_value(config.name)).to eq('original')

      described_class.transaction do
        config.update!(value: 'updated')
        config.update!(locked: false)

        expect(GlobalConfig.get_value(config_name)).to eq('original')
      end

      expect(GlobalConfig.get_value(config_name)).to eq('updated')
    end

    it 'keeps the cached value when only the lock changes' do
      GlobalConfig.get_value(config.name)

      config.update!(locked: false)

      expect(described_class).not_to receive(:find_by)
      expect(GlobalConfig.get_value(config_name)).to eq('original')
    end

    it 'keeps the cached value when a change is rolled back' do
      GlobalConfig.get_value(config.name)

      described_class.transaction do
        config.update!(value: 'updated')
        raise ActiveRecord::Rollback
      end

      expect(described_class).not_to receive(:find_by)
      expect(GlobalConfig.get_value(config_name)).to eq('original')
    end

    it 'invalidates the previous and new cache entries when a setting is renamed' do
      new_name = 'RENAMED_CACHE_TEST_CONFIG'
      GlobalConfig.get(config.name, new_name)

      config.update!(name: new_name)

      expect(GlobalConfig.get_value(config_name)).to be_nil
      expect(GlobalConfig.get_value(new_name)).to eq('original')
    end

    it 'invalidates the persisted name when a setting with an unsaved name change is deleted' do
      GlobalConfig.get_value(config.name)

      config.name = 'UNSAVED_CACHE_TEST_CONFIG'
      config.destroy!

      expect(GlobalConfig.get_value(config_name)).to be_nil
    end
  end

  # The inbox payload tells whether the token is set and the browser keeps a copy of it until the `inbox` key changes.
  describe 'inbox cache of the dashboards' do
    let(:token_key) { Channel::Whatsapp::GLOBAL_WEBHOOK_VERIFY_TOKEN_CONFIG }
    let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let(:other_account) { create(:account) }
    let(:old_key) { '1000000000' }

    before do
      described_class.where(name: token_key).delete_all
      GlobalConfig.clear_cache
      [channel.account, other_account].each { |account| store_old_key(account) }
    end

    after { GlobalConfig.clear_cache }

    def store_old_key(account)
      Redis::Alfred.setex("idb-cache-key-account-#{account.id}-inbox", old_key, 1.hour)
    end

    def inbox_key(account)
      account.cache_keys[:inbox].to_s
    end

    it 'is renewed when the webhook verify token is created, changed and deleted' do
      config = create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001')
      expect(inbox_key(channel.account)).not_to eq(old_key)

      store_old_key(channel.account)
      config.update!(value: 'fake-global-verify-token-0002')
      expect(inbox_key(channel.account)).not_to eq(old_key)

      store_old_key(channel.account)
      config.destroy!
      expect(inbox_key(channel.account)).not_to eq(old_key)
    end

    it 'is renewed only after the new token can be read, so the browser does not store the old state again' do
      configured = nil
      expect(Channel::Whatsapp.global_webhook_verify_token).to be_nil
      allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original
      allow(Rails.configuration.dispatcher).to receive(:dispatch).with('account.cache_invalidated', any_args) do
        configured = Channel::Whatsapp.global_webhook_verify_token.present?
      end

      create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001')

      expect(configured).to be(true)
    end

    it 'stays the same for accounts without WhatsApp Cloud' do
      create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001')

      expect(inbox_key(other_account)).to eq(old_key)
    end

    it 'stays the same when another setting changes or only the lock of the token changes' do
      config = create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001')
      store_old_key(channel.account)

      config.update!(locked: !config.locked)
      create(:installation_config, name: 'CACHE_TEST_CONFIG', value: 'original')

      expect(inbox_key(channel.account)).to eq(old_key)
    end
  end

  describe 'new record defaults' do
    it 'initializes serialized_value with indifferent access' do
      expect(installation_config.serialized_value).to eq({}.with_indifferent_access)
    end

    it 'returns nil for value before assignment' do
      expect(installation_config.value).to be_nil
    end
  end
end
