# Reminders of a stalled case (Crm::SupportCases::RemindStaleJob): how many
# went out since the team last moved the case, and when the last one did.
# Also turns on, for everyone already in an account, the e-mail and push
# notifications of a new case (11) and of a stalled case (12): the team asked
# to hear about cases without having to look for them. Each person can turn
# them off in Perfil > Notificações.
class AddRemindersToSupportCases < ActiveRecord::Migration[7.1]
  CASE_FLAGS = (1 << 10) | (1 << 11)

  def up
    change_table :support_cases, bulk: true do |t|
      t.integer :reminders_sent, null: false, default: 0
      t.datetime :last_reminded_at
    end
    execute("UPDATE notification_settings SET email_flags = email_flags | #{CASE_FLAGS}, push_flags = push_flags | #{CASE_FLAGS}")
  end

  def down
    execute("UPDATE notification_settings SET email_flags = email_flags & ~#{CASE_FLAGS}, push_flags = push_flags & ~#{CASE_FLAGS}")
    change_table :support_cases, bulk: true do |t|
      t.remove :reminders_sent, :last_reminded_at
    end
  end
end
