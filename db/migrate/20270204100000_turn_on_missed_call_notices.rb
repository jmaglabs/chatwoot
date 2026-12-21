# The conversation of a phone call no longer appears in Conversas nor rings as
# a new conversation. Whoever heard about new conversations, by e-mail or push,
# in an account with a "Ligação (Twilio)" inbox starts to hear about missed
# calls the same way. Each person can turn it off in Perfil > Notificações.
class TurnOnMissedCallNotices < ActiveRecord::Migration[7.1]
  NEW_CONVERSATION = 1 << 0
  MISSED_CALL = 1 << 8

  def up
    %w[email_flags push_flags].each do |column|
      execute(<<~SQL.squish)
        UPDATE notification_settings SET #{column} = #{column} | #{MISSED_CALL}
        WHERE #{column} & #{NEW_CONVERSATION} <> 0
          AND account_id IN (SELECT account_id FROM channel_twilio_voice)
      SQL
    end
  end

  # The choices stay: undoing would also erase the ones people made themselves.
  def down; end
end
