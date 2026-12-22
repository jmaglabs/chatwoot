# "Um colega assume a sua conversa" came with "Só o atribuído responde" turned off for everybody, so the
# person whose conversation was taken only saw it in the history. Turn it on (email and push) for the
# existing members, like the new ones get it (NotificationSetting::DEFAULT_*_FLAGS). Only adds the flag.
class TurnOnConversationTakenOverNotifications < ActiveRecord::Migration[7.1]
  # Notification::NOTIFICATION_TYPES conversation_taken_over: 13, a FlagShihTzu bit: 1 << (13 - 1).
  TAKEN_OVER_BIT = 4096

  def up
    execute <<~SQL.squish
      UPDATE notification_settings
      SET email_flags = email_flags | #{TAKEN_OVER_BIT}, push_flags = push_flags | #{TAKEN_OVER_BIT}
    SQL
  end

  def down; end
end
