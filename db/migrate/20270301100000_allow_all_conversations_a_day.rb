# The Curador e Auditor reads every conversation of the day unless the account
# chose a limit: a daily limit of nil means "Todas as conversas do dia". Saved
# rows keep their number (no one's choice changes); new rows read them all.
# Down puts the old defaults back on the rows that chose "Todas".
class AllowAllConversationsADay < ActiveRecord::Migration[7.1]
  COLUMNS = { crm_ai_settings: [:self_learning_daily_limit, 10], crm_ai_audit_settings: [:daily_limit, 30] }.freeze

  def up
    COLUMNS.each do |table, (column, old)|
      change_column_default table, column, from: old, to: nil
      change_column_null table, column, true
    end
  end

  def down
    COLUMNS.each do |table, (column, old)|
      execute("UPDATE #{table} SET #{column} = #{old} WHERE #{column} IS NULL")
      change_column_null table, column, false
      change_column_default table, column, from: nil, to: old
    end
  end
end
