module BlacklistRespectable
  extend ActiveSupport::Concern

  included do
    after_action :respect_blacklist
  end

  private

  # The last check before the email leaves, whoever asked for it: replies and transcripts can wait in the queue.
  def respect_blacklist
    return if @account.nil? || message.destinations.blank?
    return if ContactBlacklist.blocked_emails(@account, message.destinations).empty?

    message.perform_deliveries = false
    Rails.logger.info("Email of conversation #{@conversation.id} not sent: recipient in the blacklist")
  end
end
