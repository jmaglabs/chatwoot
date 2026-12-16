class AddMeaningAndEventRoutesToCrmFunnels < ActiveRecord::Migration[8.0]
  def change
    add_column :crm_funnel_stages, :meaning, :string, limit: 40
    add_column :crm_funnel_stages, :ai_description, :text
    add_column :crm_funnels, :event_routes, :jsonb, null: false, default: {}
  end
end
