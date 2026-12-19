# The conversations whose WhatsApp service window closes within the next hour, for lists and counts. The same answer as
# State#ending_soon?, asked to the database for many conversations at once.
#
#   ending = Whatsapp::ServiceWindow::EndingSoon.new(account)
#   ending.among(account.conversations.open).count
class Whatsapp::ServiceWindow::EndingSoon
  State = Whatsapp::ServiceWindow::State

  CHANNEL_TYPES = %w[Channel::Whatsapp Channel::TwilioSms].freeze

  # State#last_incoming_message_at
  LAST_INCOMING_MESSAGE = <<~SQL.squish.freeze
    (SELECT MAX(messages.created_at) FROM messages
     WHERE messages.conversation_id = conversations.id AND messages.account_id = conversations.account_id
     AND messages.message_type = #{Message.message_types[:incoming]})
  SQL
  # State#recorded_activity_at
  RECORDED_ACTIVITY = <<~SQL.squish.freeze
    (SELECT whatsapp_service_windows.last_customer_window_activity_at FROM whatsapp_service_windows
     WHERE whatsapp_service_windows.contact_inbox_id = conversations.contact_inbox_id)
  SQL

  def initialize(account, settings: Whatsapp::ServiceWindow::Settings.current)
    @account = account
    @settings = settings
  end

  def among(conversations)
    opened_after = Time.current - State.duration(@settings)
    conversations.where(inbox_id: inbox_ids)
                 .where("tsrange(:from, :to, '(]') @> #{last_activity}", from: opened_after, to: opened_after + State::ENDING_SOON)
  end

  # The inboxes of the account with a service window.
  def inbox_ids
    @inbox_ids ||= @account.inboxes.where(channel_type: CHANNEL_TYPES).preload(:channel)
                           .select { |inbox| State.applicable?(inbox) }.map(&:id)
  end

  private

  # State#last_activity_at
  def last_activity
    @settings.automatic_control? ? "COALESCE(#{RECORDED_ACTIVITY}, #{LAST_INCOMING_MESSAGE})" : LAST_INCOMING_MESSAGE
  end
end
