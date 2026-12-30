# Invitations to answer a conversation together and what else a person is told in a window about who
# answers it (ConversationAttendanceNotice). The invitation also reaches the bell, by e-mail and push,
# turned on for the existing members like the new ones get it (NotificationSetting::DEFAULT_*_FLAGS).
class CreateConversationAttendanceNotices < ActiveRecord::Migration[7.1]
  # Notification::NOTIFICATION_TYPES conversation_invite: 14, a FlagShihTzu bit: 1 << (14 - 1).
  INVITE_BIT = 8192

  def up
    create_notices
    execute <<~SQL.squish
      UPDATE notification_settings
      SET email_flags = email_flags | #{INVITE_BIT}, push_flags = push_flags | #{INVITE_BIT}
    SQL
  end

  def down
    drop_table :conversation_attendance_notices
  end

  private

  def create_notices
    create_table :conversation_attendance_notices do |t|
      t.bigint :account_id, null: false
      t.bigint :conversation_id, null: false
      t.bigint :user_id, null: false, index: true
      t.bigint :actor_id, index: true
      t.string :kind, null: false
      t.string :outcome
      t.bigint :note_message_id
      t.datetime :closed_at
      t.timestamps
    end
    add_index :conversation_attendance_notices, [:account_id, :user_id], where: 'closed_at IS NULL', name: 'index_attendance_notices_open_by_person'
    add_index :conversation_attendance_notices, [:conversation_id, :user_id], unique: true, where: "kind = 'invite' AND closed_at IS NULL",
                                                                              name: 'index_attendance_notices_open_invites'
    add_index :conversation_attendance_notices, :conversation_id
  end
end
