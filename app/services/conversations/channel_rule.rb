# The one rule that separates email from channel conversations. Channel
# conversations come from every inbox that is not an email inbox (WhatsApp,
# website, social, API...). Email conversations live in the Webmail, so the
# conversation lists, counts, search, notifications, realtime events and the
# reports all ask this module instead of checking the channel type themselves.
module Conversations::ChannelRule
  EMAIL_CHANNEL_TYPES = %w[Channel::Email].freeze

  module_function

  def email_inbox_ids(account)
    account.inboxes.where(channel_type: EMAIL_CHANNEL_TYPES).select(:id)
  end

  def email_inbox?(inbox)
    inbox.present? && EMAIL_CHANNEL_TYPES.include?(inbox.channel_type)
  end

  def email_conversation?(conversation)
    email_inbox?(conversation&.inbox)
  end

  # Records of `relation` (conversations, messages...) outside email inboxes.
  def channels(relation, account)
    relation.where.not(inbox_id: email_inbox_ids(account))
  end

  def email(relation, account)
    relation.where(inbox_id: email_inbox_ids(account))
  end
end
