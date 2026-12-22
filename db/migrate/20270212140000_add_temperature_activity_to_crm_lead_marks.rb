# Automatic temperature of a lead (Crm::Leads::Temperature): when the
# temperature was last set, whether the system set it, and the last message of
# the contact while a lead. Marks that already have a temperature start the
# count now, so nothing cools down right after the release.
class AddTemperatureActivityToCrmLeadMarks < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_lead_marks, bulk: true do |t|
      t.datetime :temperature_changed_at
      t.boolean :temperature_auto, null: false, default: false
      t.datetime :last_contact_message_at

      t.index [:temperature, :temperature_changed_at], name: 'index_crm_lead_marks_on_temperature_and_date'
    end
    reversible { |direction| direction.up { start_the_count } }
  end

  private

  def start_the_count
    marks = Class.new(ActiveRecord::Base) { self.table_name = 'crm_lead_marks' }
    marks.reset_column_information
    marks.where.not(temperature: nil).update_all(temperature_changed_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end
end
