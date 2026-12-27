require 'rails_helper'
require Rails.root.join('db/migrate/20261231200000_create_crm_ai_provider_keys')
require Rails.root.join('db/migrate/20270303100000_fill_main_ai_from_agentless_choice')

RSpec.describe CreateCrmAiProviderKeys do
  include_context 'with CRM AI account key encryption'

  let(:migration) { described_class.new }
  let(:fixture_key) { 'fixture-account-key-9xYz' }

  around { |example| ActiveRecord::Migration.suppress_messages { example.run } }

  # It ran when a provider had one key; AllowSeveralAiKeysPerProvider removed this index later.
  before { ActiveRecord::Base.connection.add_index(:crm_ai_provider_keys, %i[account_id provider], unique: true, name: 'one_key_per_provider') }

  # An account as the previous image left it: one key in crm_ai_settings, agents without a provider.
  def account_before(**attributes)
    create(:crm_ai_setting, :active, api_key: fixture_key, **attributes).account
  end

  def agent_before(account, model: nil)
    create(:crm_ai_agent, account: account).tap do |agent|
      agent.update_columns(provider: nil, model: model) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def raw(record, column)
    record.reload.read_attribute_before_type_cast(column)
  end

  it 'turns the account key into the key of its provider without touching the encrypted text' do
    account = account_before(provider: 'anthropic')
    setting = CrmAiSetting.find_by!(account: account)
    setting.update_columns(api_key_updated_at: 2.days.ago.change(usec: 0)) # rubocop:disable Rails/SkipsModelValidations

    migration.copy_account_choices

    key = CrmAiProviderKey.sole
    expect(key).to have_attributes(account: account, provider: 'anthropic', api_key: fixture_key, api_key_hint: '9xYz',
                                   api_key_updated_at: setting.reload.api_key_updated_at, api_base_url: nil)
    expect(raw(key, :api_key)).to eq(raw(setting, :api_key))
    expect(raw(key, :api_key)).not_to include(fixture_key)
    expect(setting.api_key).to eq(fixture_key)
  end

  it 'gives the agents that provider and the model they already used' do
    account = account_before(provider: nil, model: 'gpt-old-account-model')
    default = agent_before(account)
    chosen = agent_before(account, model: 'gpt-6-sol')

    migration.copy_account_choices

    expect(default.reload).to have_attributes(provider: 'openai', model: 'gpt-6-luna')
    expect(chosen.reload).to have_attributes(provider: 'openai', model: 'gpt-6-sol')
    expect([default, chosen]).to all(be_valid)
  end

  it 'starts AI without an agent with the provider and model in use' do
    models = { 'openai' => 'gpt-6-luna', 'anthropic' => 'claude-haiku-4-5', 'gemini' => 'gemini-3.5-flash-lite' }
    accounts = models.keys.index_with { |provider| account_before(provider: provider) }

    migration.copy_account_choices
    FillMainAiFromAgentlessChoice.new.fill_main_ai

    accounts.each do |provider, account|
      setting = CrmAiSetting.find_by!(account: account)
      expect(setting).to have_attributes(agentless_provider: provider, agentless_model: models[provider])
      expect(Crm::Ai::Client.new(account: account, feature: 'reply_suggestion').blocked_reason).to be_nil
    end
  end

  it 'keeps the API address and the model the account used with it' do
    allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
    account = account_before(api_base_url: 'https://llm.example.com/v1', model: 'llama-fixture')
    agent = agent_before(account)

    migration.copy_account_choices

    expect(CrmAiProviderKey.sole.api_base_url).to eq('https://llm.example.com/v1')
    expect(agent.reload.model).to eq('llama-fixture')
    expect(CrmAiSetting.sole.agentless_model).to eq('llama-fixture')
  end

  it 'leaves accounts without a key, and a saved OpenRouter key, as they were' do
    setting = create(:crm_ai_setting, :active, :with_openrouter_key, provider: 'openai')
    agent = agent_before(setting.account)
    router_key = raw(setting, :openrouter_api_key)

    migration.copy_account_choices

    expect(CrmAiProviderKey.count).to eq(0)
    expect(setting.reload).to have_attributes(agentless_provider: nil, agentless_model: nil, openrouter_api_key: 'fixture-openrouter-key')
    expect(raw(setting, :openrouter_api_key)).to eq(router_key)
    expect(agent.reload).to have_attributes(provider: nil, model: nil)
  end

  it 'can run again without changing what was chosen later' do
    account = account_before
    agent = agent_before(account)
    migration.copy_account_choices
    CrmAiProviderKey.sole.update!(api_key: 'fixture-newer-key-AAAA')
    agent.reload.update!(model: 'gpt-6-sol')

    migration.copy_account_choices

    expect(CrmAiProviderKey.sole.api_key).to eq('fixture-newer-key-AAAA')
    expect(agent.reload.model).to eq('gpt-6-sol')
  end

  describe 'going back' do
    it 'gives the account a key back when the old columns have none' do
      account = create(:crm_ai_setting, :active).account
      create(:crm_ai_provider_key, account: account, provider: 'gemini', api_key: fixture_key)
      key = CrmAiProviderKey.sole
      setting = CrmAiSetting.find_by!(account: account)
      setting.update_columns(provider: nil, api_key: nil, api_key_hint: nil, api_key_updated_at: nil) # rubocop:disable Rails/SkipsModelValidations

      migration.send(:restore_account_keys)

      expect(setting.reload).to have_attributes(provider: 'gemini', api_key: fixture_key, api_key_hint: '9xYz')
      expect(raw(setting, :api_key)).to eq(raw(key, :api_key))
    end

    it 'clears the model of agents of other providers, which the old image could not use' do
      account = account_before(provider: 'openai')
      migration.copy_account_choices
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      same = create(:crm_ai_agent, account: account, model: 'gpt-6-sol')
      other = create(:crm_ai_agent, account: account, provider: 'anthropic', model: 'claude-haiku-4-5')

      migration.send(:clear_models_of_other_providers)

      expect([same.reload.model, other.reload.model]).to eq(['gpt-6-sol', nil])
    end
  end
end
