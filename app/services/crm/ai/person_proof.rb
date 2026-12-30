# Whether who writes in a conversation is really its contact, and only that person. Contacts are found and joined by
# phone or email, and in some places anybody can type them (website chat, API, forms, chatbots): whoever types the
# email of someone else lands on that person's contact, or brings their own number to it.
#
#   Crm::Ai::PersonProof.proven?(conversation)  # => may the AI use here what belongs to the contact?
#   Crm::Ai::PersonProof.one_person?(contact)   # => is all the contact has of a single person?
#
# Two things are needed:
# - the session: the platform says who writes and the answer goes back to that same address. An email is one while the
#   address of the conversation is still the one of the contact, since the answer goes to the contact's (a forged
#   sender never reads it). A caller number can be faked: a call counts only when the contact was born in it and has
#   no other session. A group is never one person, and a tweet is answered in public;
# - the contact: a verified identity (HMAC) proves the identifier and nothing else, never the email or phone sent
#   with it. So a website or API session next to another channel is never proof, verified or not.
#
# contacts.typed_link_at remembers it after the session or the form is gone. Who writes an email or phone that nobody
# proved calls one of these, before saving the contact:
#
#   Crm::Ai::PersonProof.typed_address(contact)  # it got an email or phone somebody typed
#   Crm::Ai::PersonProof.typed_changes(contact)  # the same, if its email or phone is about to change
#   Crm::Ai::PersonProof.typed_join(contact)     # what was typed joined it to somebody else's session
#
# From then on a new address may be of another person. What a person of the team writes in the contact is trusted.
module Crm::Ai::PersonProof
  PLATFORM_CHANNELS = %w[Channel::Whatsapp Channel::Sms Channel::TwilioSms Channel::FacebookPage Channel::Instagram Channel::Telegram
                         Channel::Line Channel::Tiktok Channel::TwitterProfile].freeze
  EMAIL_CHANNEL = 'Channel::Email'.freeze
  TYPED_CHANNELS = %w[Channel::WebWidget Channel::Api].freeze
  # A contact and its first session are created together.
  BORN_TOGETHER = 1.minute
  # typed_link_at of a contact joined by what was typed: no session is from before it.
  ALWAYS = Time.zone.at(0).freeze
  PHONE_SOURCE = /\A(whatsapp:)?\+?\d+\z/

  class << self
    def proven?(conversation)
      proven_session?(conversation) && one_person?(conversation.contact)
    end

    # Only the first half: for several conversations of a contact already known to be one_person?.
    def proven_session?(conversation)
      contact = conversation&.contact
      session = conversation&.contact_inbox
      return false if contact.nil? || session.nil? || conversation.group_chat? || conversation.tweet?

      session_proven?(contact, session, conversation.inbox.channel_type)
    end

    def one_person?(contact)
      return false if contact.nil? || contact.typed_link_at == ALWAYS

      sessions = contact.contact_inboxes.includes(:inbox).to_a
      typed = sessions.select { |session| TYPED_CHANNELS.include?(session.inbox&.channel_type) }
      return only_typed?(contact, sessions) if typed.any?

      contact.typed_link_at.nil? || known_before_typed?(contact, sessions)
    end

    def typed_address(contact)
      contact.typed_link_at ||= Time.current
    end

    def typed_changes(contact)
      typed_address(contact) if contact.email_changed? || contact.phone_number_changed?
    end

    def typed_join(contact)
      contact.typed_link_at = ALWAYS
    end

    private

    def session_proven?(contact, session, channel_type)
      case channel_type
      when *PLATFORM_CHANNELS, *TYPED_CHANNELS then true
      when EMAIL_CHANNEL then session.source_id.to_s.casecmp?(contact.email.to_s)
      else contact.contact_inboxes.load.one? && born_together?(contact, session.created_at)
      end
    end

    # Born in one of its sessions, so it was nobody else's, and either has no other or all are of the same identifier.
    def only_typed?(contact, sessions)
      return false unless sessions.any? { |session| born_together?(contact, session.created_at) }

      sessions.one? || sessions.all? { |session| session.hmac_verified? && TYPED_CHANNELS.include?(session.inbox&.channel_type) }
    end

    # Every address already wrote before the typed one came, or it is a contact made by a form where one address writes.
    def known_before_typed?(contact, sessions)
      since = sessions.group_by { |session| address(session) }.transform_values { |same| same.map(&:created_at).min }
      return true if since.values.all? { |created_at| created_at < contact.typed_link_at }

      since.one? && born_together?(contact, contact.typed_link_at)
    end

    # The same number writes to several numbers of the company: it is one address.
    def address(session)
      source = session.source_id.to_s.downcase
      source.match?(PHONE_SOURCE) ? source.gsub(/\D/, '') : source
    end

    def born_together?(contact, time)
      (contact.created_at - time).abs <= BORN_TOGETHER
    end
  end
end
