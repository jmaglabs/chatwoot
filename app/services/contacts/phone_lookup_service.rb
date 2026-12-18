# Finds the contact of a phone number typed by an agent. A country may store the same phone in more
# than one format (Brazil with and without the ninth digit), so every equivalent one is matched.
class Contacts::PhoneLookupService
  PHONE_NUMBER_PATTERN = /\A\+?[1-9]\d{7,14}\z/

  pattr_initialize [:account!, :phone_number!]

  # The exact number comes first, then its equivalents.
  def phone_numbers
    return [] unless phone_number.to_s.match?(PHONE_NUMBER_PATTERN)

    @phone_numbers ||= begin
      normalizer = Whatsapp::PhoneNumberNormalizationService.new(nil)
      normalizer.phone_number_candidates(phone_number.delete_prefix('+')).map { |digits| "+#{digits}" }
    end
  end

  def perform
    account.contacts.where(phone_number: phone_numbers).order(:id).min_by { |contact| phone_numbers.index(contact.phone_number) }
  end

  # The phone has no unique index, so two requests for the same new number wait for each other.
  # Must run inside a transaction: the lock is released when it ends.
  def perform_with_lock
    return if phone_numbers.empty?

    key = "contact_phone:#{account.id}:#{phone_numbers.min}"
    ActiveRecord::Base.connection.select_value(
      ActiveRecord::Base.sanitize_sql_array(['SELECT 1 FROM pg_advisory_xact_lock(hashtext(?))', key])
    )
    perform
  end
end
