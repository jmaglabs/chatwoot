# Meta's user_preferences webhook: the customer asked, inside WhatsApp, to stop or to receive again
# the marketing messages of this number. Saves the choice (WhatsappMarketingPreference), which stops
# campaigns, and shows it as a system notice in the latest conversation. Unknown people are ignored:
# no contact, conversation or customer message is created.
class Whatsapp::MarketingPreferencesService
  CATEGORY = 'marketing_messages'.freeze
  VALUES = { 'stop' => true, 'resume' => false }.freeze

  pattr_initialize [:channel!, :value!]

  def perform
    Array(value[:user_preferences]).grep(Hash).each do |preference|
      next unless preference[:category] == CATEGORY && VALUES.key?(preference[:value])

      contacts_for(preference).each { |contact| apply(contact, preference) }
    end
  end

  private

  delegate :inbox, :account, to: :channel

  def apply(contact, preference)
    opted_out = VALUES[preference[:value]]
    changed = WhatsappMarketingPreference.record!(
      contact: contact, phone_number_id: channel.provider_config['phone_number_id'], opted_out: opted_out, changed_at: changed_at(preference)
    )
    add_notice(contact, opted_out) if changed
  end

  def changed_at(preference)
    seconds = preference[:timestamp].to_i
    seconds.positive? ? [Time.zone.at(seconds), Time.current].min : Time.current
  end

  # The same person can be a contact by WhatsApp id and another one by phone: both stop.
  def contacts_for(preference)
    numbers = phone_numbers(preference[:wa_id])
    source_ids = [preference[:parent_user_id], preference[:user_id], *numbers].compact_blank.map(&:to_s)
    by_inbox = Contact.where(id: inbox.contact_inboxes.where(source_id: source_ids).select(:contact_id))
    by_phone = account.contacts.where(phone_number: numbers.map { |number| "+#{number}" })
    by_inbox.or(Contact.where(id: by_phone.select(:id))).where(account_id: account.id).to_a
  end

  def phone_numbers(wa_id)
    digits = wa_id.to_s.gsub(/\D/, '')
    digits.present? ? Whatsapp::PhoneNumberNormalizationService.new(inbox).phone_number_candidates(digits) : []
  end

  def add_notice(contact, opted_out)
    conversation = inbox.conversations.where(contact_id: contact.id).order(last_activity_at: :desc, id: :desc).first
    return if conversation.nil?

    conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :activity,
                                  content: notice_text(opted_out))
  end

  def notice_text(opted_out)
    MetaCapi::Alert.in_account_locale(account) do
      I18n.t("whatsapp_marketing_preferences.#{opted_out ? 'stopped' : 'resumed'}")
    end
  end
end
