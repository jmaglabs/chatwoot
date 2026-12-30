# Whether who writes in a conversation is really its contact. Contacts are joined by phone or email, and in some
# channels the visitor just types them: whoever types the email of someone else lands on that person's contact.
#
#   Crm::Ai::PersonProof.proven?(conversation)            # => may the AI use here what belongs to the contact?
#   Crm::Ai::PersonProof.joined_by_typed_details?(contact) # => may the contact hold more than one person?
#
# Proven: the platform says who writes and the answer goes back to that same address. An email is one while the
# address of the conversation is still the one of the contact, since the answer goes to the contact's (a forged
# sender never reads it). The website chat, the API and calls (a caller number can be faked) are proven only with a
# verified identity (HMAC), or when the contact was born in that session and has no other: there is nothing of
# anybody else to show. A group is never one person, and a tweet is answered in public.
module Crm::Ai::PersonProof
  PLATFORM_CHANNELS = %w[Channel::Whatsapp Channel::Sms Channel::TwilioSms Channel::FacebookPage Channel::Instagram Channel::Telegram
                         Channel::Line Channel::Tiktok Channel::TwitterProfile].freeze
  EMAIL_CHANNEL = 'Channel::Email'.freeze
  TYPED_CHANNELS = %w[Channel::WebWidget Channel::Api].freeze
  # A contact and its first session are created together.
  BORN_TOGETHER = 1.minute

  class << self
    def proven?(conversation)
      return false if conversation&.contact.nil? || conversation.contact_inbox.nil?
      return false if conversation.group_chat? || conversation.tweet?

      proven_session?(conversation.inbox.channel_type, conversation.contact, conversation.contact_inbox)
    end

    # An unverified website or API session next to another one: the details typed there may have joined two people,
    # and from then on even a proven channel of one finds the contact of the other.
    def joined_by_typed_details?(contact)
      sessions = contact.contact_inboxes.includes(:inbox).to_a
      sessions.many? && sessions.any? { |session| !session.hmac_verified? && TYPED_CHANNELS.include?(session.inbox&.channel_type) }
    end

    private

    def proven_session?(channel_type, contact, session)
      case channel_type
      when *PLATFORM_CHANNELS then true
      when EMAIL_CHANNEL then session.source_id.to_s.casecmp?(contact.email.to_s)
      else session.hmac_verified? || only_session?(contact, session)
      end
    end

    def only_session?(contact, session)
      contact.contact_inboxes.load.one? && (contact.created_at - session.created_at).abs <= BORN_TOGETHER
    end
  end
end
