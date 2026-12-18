require 'rails_helper'
require Rails.root.join('db/migrate/20261230100000_add_model_to_crm_ai_agents')

RSpec.describe AddModelToCrmAiAgents do
  it 'copies the model of the account to its agents and leaves the others on the default' do
    setting = create(:crm_ai_setting, provider: 'openai', model: 'gpt-6-sol')
    agent = create(:crm_ai_agent, account: setting.account)
    chosen = create(:crm_ai_agent, account: setting.account, model: 'gpt-6-luna')
    without_model = create(:crm_ai_agent, account: create(:crm_ai_setting, provider: 'openai', model: nil).account)
    without_setting = create(:crm_ai_agent)

    described_class.new.copy_account_models

    expect([agent, chosen, without_model, without_setting].map { |record| record.reload.model }).to eq(['gpt-6-sol', 'gpt-6-luna', nil, nil])
    expect(setting.reload.model).to eq('gpt-6-sol')
  end
end
