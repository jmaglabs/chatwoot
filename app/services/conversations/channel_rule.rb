# The one rule that says which conversations belong to the Conversas area.
# Channel conversations come from every inbox that has no page of its own
# (WhatsApp, website, social, API...). Two kinds of inbox live elsewhere:
#   email - the Webmail (Channel::Email)
#   phone - the Ligações page (Channel::TwilioVoice): the conversation only
#           keeps the call line, the recording, the AI summary and the message
# The conversation lists, counts, search, notifications and realtime events ask
# this module instead of checking the channel type themselves. The reports use
# only the email part: phone conversations count there as before.
module Conversations::ChannelRule
  EMAIL_CHANNEL_TYPES = %w[Channel::Email].freeze
  PHONE_CHANNEL_TYPES = %w[Channel::TwilioVoice].freeze

  module_function

  def email_inbox_ids(account)
    account.inboxes.where(channel_type: EMAIL_CHANNEL_TYPES).select(:id)
  end

  def phone_inbox_ids(account)
    account.inboxes.where(channel_type: PHONE_CHANNEL_TYPES).select(:id)
  end

  def email_inbox?(inbox)
    inbox.present? && EMAIL_CHANNEL_TYPES.include?(inbox.channel_type)
  end

  def email_conversation?(conversation)
    email_inbox?(conversation&.inbox)
  end

  def phone_conversation?(conversation)
    PHONE_CHANNEL_TYPES.include?(conversation&.inbox&.channel_type)
  end

  # Records of `relation` (conversations, messages...) of the Conversas area.
  def channels(relation, account)
    relation.where.not(inbox_id: account.inboxes.where(channel_type: EMAIL_CHANNEL_TYPES + PHONE_CHANNEL_TYPES).select(:id))
  end

  def email(relation, account)
    relation.where(inbox_id: email_inbox_ids(account))
  end

  # Records of `relation` without the phone inboxes, email included.
  def without_phone(relation, account)
    relation.where.not(inbox_id: phone_inbox_ids(account))
  end

  # Records of `relation` without the email inboxes, phone included.
  def without_email(relation, account)
    relation.where.not(inbox_id: email_inbox_ids(account))
  end
end
