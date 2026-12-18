# Each AI agent has its own model now. The agents of an account that had chosen one keep it, so no
# agent changes how it answers; the others stay blank and use the provider's default, as before.
# crm_ai_settings.model stays: accounts with their own API address still use it.
class AddModelToCrmAiAgents < ActiveRecord::Migration[8.0]
  # rubocop:disable Style/OneClassPerFile
  class Setting < ActiveRecord::Base
    self.table_name = 'crm_ai_settings'
  end

  class Agent < ActiveRecord::Base
    self.table_name = 'crm_ai_agents'
  end
  # rubocop:enable Style/OneClassPerFile

  def up
    add_column :crm_ai_agents, :model, :string, limit: 120
    copy_account_models
  end

  def down
    remove_column :crm_ai_agents, :model
  end

  def copy_account_models
    Agent.reset_column_information
    Setting.where.not(model: [nil, '']).find_each do |setting|
      Agent.where(account_id: setting.account_id, model: nil).update_all(model: setting.model) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
