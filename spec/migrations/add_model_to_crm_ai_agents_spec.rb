require 'rails_helper'
require Rails.root.join('db/migrate/20261230100000_add_model_to_crm_ai_agents')

RSpec.describe AddModelToCrmAiAgents do
  # Agents as they were on that day: without a provider, and only with the model given here.
  def agent(setting, model = nil)
    create(:crm_ai_agent, account: setting.account).tap do |item|
      item.update_columns(provider: nil, model: model) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  it 'copies the model of the account to its agents and leaves the others on the default' do
    setting = create(:crm_ai_setting, provider: 'openai', model: 'gpt-6-sol')
    agents = [agent(setting), agent(setting, 'gpt-6-luna'), agent(create(:crm_ai_setting, provider: 'openai', model: nil))]

    described_class.new.copy_account_models

    expect(agents.map { |record| record.reload.model }).to eq(['gpt-6-sol', 'gpt-6-luna', nil])
    expect(setting.reload.model).to eq('gpt-6-sol')
  end
end
