# Decides which email inboxes and threads a user can see in the Webmail mailbox.
# Administrators see every email inbox of the account; agents only the email
# inboxes they are members of (same rule as Conversations::PermissionFilterService).
class Webmail::Access
  attr_reader :user, :account

  def initialize(user:, account:)
    @user = user
    @account = account
  end

  def administrator?
    account_user&.administrator? || false
  end

  def inboxes
    @inboxes ||= begin
      scope = account.inboxes.not_pending_deletion.where(channel_type: 'Channel::Email')
      administrator? ? scope : scope.where(id: user.inboxes.where(account_id: account.id).select(:id))
    end
  end

  def conversations
    ::Conversations::PermissionFilterService.new(account.conversations, user, account).perform
                                            .where(inbox_id: inboxes.select(:id))
  end

  # Same signal as the inbox settings page: IMAP errors flag the channel, and
  # Google/Microsoft inboxes also need a new sign-in when their tokens are gone.
  def self.needs_reconnect?(inbox)
    channel = inbox.channel
    return false unless channel.is_a?(Channel::Email)
    return true if channel.reauthorization_required?

    (channel.microsoft? || channel.google? || channel.legacy_google?) && channel.provider_config.blank?
  end

  def find_inbox!(id)
    inboxes.find(id)
  end

  def find_thread!(display_id)
    conversations.find_by!(display_id: display_id)
  end

  private

  def account_user
    @account_user ||= AccountUser.find_by(account_id: account.id, user_id: user.id)
  end
end
