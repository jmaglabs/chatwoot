# The one rule of the blacklist: a person in it receives nothing from the
# account. Everything that sends a message, an email or makes a call asks here
# when it is created and again right before it goes out.
#
#   ContactBlacklist.blocked?(contact)
#   ContactBlacklist.address_blocked?(account, phone: '+5511...')  # or email:
#   ContactBlacklist.message_error(message)  # => text for the team, or nil when it may go out
#
# The person is recognized by the contact and by the phone, email and channel ids
# it has or had, so a contact deleted, created again or imported stays blocked.
module ContactBlacklist
  CODE = 'contact_blacklisted'.freeze
  # What was skipped => how long the same notice stays quiet in the conversation.
  NOTICES = { automation: 24.hours, macro: nil, csat: nil, auto_resolve: nil, transcript: nil, slack: nil }.freeze

  class << self
    def blocked?(contact)
      entry_for(contact).present?
    end

    # The entry that blocks the contact: its own, or one of another contact with the same address.
    def entry_for(contact)
      return if contact.nil? || !used?(contact.account_id)

      own_entry(contact) || matching(contact.account_id, ContactBlacklist::Fingerprints.for_contact(contact)).first
    end

    def address_blocked?(account, phone: nil, email: nil)
      return false if (phone.blank? && email.blank?) || !used?(account.id)

      digests = [ContactBlacklist::Fingerprints.phone(account.id, phone), ContactBlacklist::Fingerprints.email(account.id, email)].compact
      return true if matching(account.id, digests).exists?

      # The person may be in the blacklist by another address.
      contacts = phone.present? ? account.contacts.where(phone_number: phone) : account.contacts.where(email: email.strip.downcase)
      contacts.any? { |contact| blocked?(contact) }
    end

    # Each item can be a list too ("ana@example.com, bia@example.com").
    def blocked_emails(account, emails)
      return [] if emails.blank? || !used?(account.id)

      list = emails.flat_map { |email| email.to_s.split(/[,;]/) }.compact_blank
      list.map { |email| bare_email(email.strip) }.uniq.select { |email| address_blocked?(account, email: email) }
    end

    # Why this message must not reach the customer (ContactBlacklist::MessageCheck).
    def message_error(message)
      ContactBlacklist::MessageCheck.new(message).error
    end

    def add!(contact, reason: nil, created_by: nil)
      existing = entry_for(contact)
      return existing if existing

      entry = ContactBlacklistEntry.create!(account_id: contact.account_id, contact: contact, reason: reason.presence, created_by: created_by)
      remember(entry, ContactBlacklist::Fingerprints.for_contact(contact))
      entry
    rescue ActiveRecord::RecordNotUnique
      own_entry(contact)
    end

    # Frees the person. Another contact in the blacklist that shares an address with this one stays in it.
    def remove!(contact)
      ContactBlacklistEntry.transaction do
        digests = ContactBlacklist::Fingerprints.for_contact(contact)
        entries = matching(contact.account_id, digests).to_a | [own_entry(contact)].compact
        others, freed = entries.partition { |entry| entry.contact_id.present? && entry.contact_id != contact.id }
        freed.each(&:destroy!)
        ContactBlacklistIdentity.where(contact_blacklist_entry_id: others.map(&:id), digest: digests).delete_all
        entries.any?
      end
    end

    # Learns the new addresses of a contact in the blacklist. The old ones stay, so that editing the
    # contact does not free it. A contact created again takes the entry of the deleted one.
    def sync!(contact)
      return unless used?(contact.account_id)

      digests = ContactBlacklist::Fingerprints.for_contact(contact)
      entry = own_entry(contact) || matching(contact.account_id, digests).find_by(contact_id: nil)&.tap { |orphan| orphan.update!(contact: contact) }
      remember(entry, digests) if entry
    end

    # The merged contact is in the blacklist when either one was.
    def merge!(base:, mergee:)
      entry = own_entry(base)
      inherited = entry_for(mergee)
      return if entry.nil? && inherited.nil?

      entry ||= ContactBlacklistEntry.create!(
        inherited.slice(:account_id, :reason, :created_by_id, :created_at).merge(contact: base)
      )
      remember(entry, [base, mergee].flat_map { |contact| ContactBlacklist::Fingerprints.for_contact(contact) })
      return unless inherited&.contact_id == mergee.id

      remember(entry, inherited.identities.pluck(:digest))
      inherited.destroy!
    end

    # The contact is about to be deleted: what blocks the person stays, what was written about them does not.
    def forget_contact!(contact)
      entry = own_entry(contact)
      return if entry.nil?

      remember(entry, ContactBlacklist::Fingerprints.for_contact(contact))
      entry.update!(reason: nil)
    end

    # Tells the team, in the conversation, that something automatic was not sent.
    def notify_skipped!(conversation, kind)
      content = text(conversation.account, "notices.#{kind}")
      quiet = NOTICES.fetch(kind)
      return if quiet && conversation.messages.activity.exists?(content: content, created_at: quiet.ago..)

      conversation.messages.create(account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :activity, content: content)
    end

    # In the language of the account: most of it is written by jobs.
    def text(account, key, **)
      I18n.with_locale(account&.locale || I18n.default_locale) { I18n.t("contact_blacklist.#{key}", **) }
    end

    private

    # Most accounts have no blacklist: one cheap query and nothing else.
    def used?(account_id)
      ContactBlacklistEntry.exists?(account_id: account_id)
    end

    def own_entry(contact)
      ContactBlacklistEntry.find_by(account_id: contact.account_id, contact_id: contact.id) if contact.id
    end

    def matching(account_id, digests)
      ids = ContactBlacklistIdentity.where(account_id: account_id, digest: digests).select(:contact_blacklist_entry_id)
      ContactBlacklistEntry.where(id: ids).order(:id)
    end

    def remember(entry, digests)
      rows = digests.uniq.map { |digest| { account_id: entry.account_id, contact_blacklist_entry_id: entry.id, digest: digest } }
      ContactBlacklistIdentity.insert_all(rows) if rows.any? # rubocop:disable Rails/SkipsModelValidations
    end

    # "Ana <ana@example.com>" => "ana@example.com"
    def bare_email(email)
      Mail::Address.new(email).address.presence || email
    rescue Mail::Field::ParseError
      email
    end
  end
end
