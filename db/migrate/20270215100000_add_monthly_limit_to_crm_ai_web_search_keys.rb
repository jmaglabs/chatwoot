# The most searches of one web search service per month in the account (e.g.
# the Serper credits the Prospector may spend). Empty: no limit.
class AddMonthlyLimitToCrmAiWebSearchKeys < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_web_search_keys, :monthly_limit, :integer
  end
end
