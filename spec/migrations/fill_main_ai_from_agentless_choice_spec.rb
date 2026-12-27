# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270303100000_fill_main_ai_from_agentless_choice')

RSpec.describe FillMainAiFromAgentlessChoice do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:setting) { create(:crm_ai_setting, :active, account: account) }

  around { |example| ActiveRecord::Migration.suppress_messages { example.run } }

  def chose(provider, model, chain: [])
    setting.update_columns(agentless_provider: provider, agentless_model: model, ai_chain: chain) # rubocop:disable Rails/SkipsModelValidations
  end

  def chain_after
    2.times { described_class.new.up } # running again changes nothing
    setting.reload.ai_chain
  end

  it 'makes the old choice the main AI of an account without one, with the key it used' do
    key = create(:crm_ai_provider_key, account: account)
    create(:crm_ai_provider_key, account: account, api_key: 'fixture-second-key-2222')
    create(:crm_ai_provider_key, provider: 'openai')
    chose('openai', 'gpt-6-luna')

    expect(chain_after).to eq([{ 'provider' => 'openai', 'key_id' => key.id, 'model' => 'gpt-6-luna' }])
    expect(setting).to be_valid
    expect(setting).to have_attributes(agentless_provider: 'openai', agentless_model: 'gpt-6-luna')
    expect(Crm::Ai::AccountProvider.without_agent(account.reload)).to have_attributes(key: key, model: 'gpt-6-luna')
  end

  it 'takes the OpenRouter key that is turned on' do
    key = create(:crm_ai_voice_key, account: account, provider: 'openrouter')
    chose('openrouter', 'openai/gpt-6-luna')
    expect(chain_after).to eq([{ 'provider' => 'openrouter', 'key_id' => key.id, 'model' => 'openai/gpt-6-luna' }])

    key.update_columns(enabled: false) # rubocop:disable Rails/SkipsModelValidations
    chose('openrouter', 'openai/gpt-6-luna')
    expect(chain_after).to eq([])
  end

  it 'leaves the list the account already has, a choice without a key and an account that had none' do
    key = create(:crm_ai_provider_key, account: account)
    list = [{ 'provider' => 'openai', 'key_id' => key.id, 'model' => 'gpt-6-sol' }]

    chose('openai', 'gpt-6-luna', chain: list)
    expect(chain_after).to eq(list)

    [['anthropic', 'claude-haiku-4-5'], [nil, nil], ['account', nil]].each do |provider, model|
      chose(provider, model)
      expect(chain_after).to eq([])
    end
  end
end
