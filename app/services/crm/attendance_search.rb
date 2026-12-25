# Search of Atendimento (?q=): the contact's name, email or phone, the
# conversation number (#123) or the text of the customer's last message, the one
# the card shows. It runs in the database over the conversations of the list it
# narrows, so the counts and the pages stay right with thousands of conversations.
#
#   "#3808"          that conversation number only
#   "3808"           the number, or a phone or a name with it
#   "(21) 96633-72"  the phone by its digits, whatever the format typed
class Crm::AttendanceSearch
  MAX_CHARS = 100
  MIN_PHONE_DIGITS = 4

  def initialize(account, query)
    @account = account
    @text = query.to_s.squish.first(MAX_CHARS)
  end

  def text
    @text.presence
  end

  def apply(scope)
    return scope if @text.blank?

    ids = scope.unscope(:order).reselect(:id)
    base = Conversation.where(account_id: @account.id, id: ids)
    return scope.where(id: base.where(display_id: number).select(:id)) if @text.start_with?('#')

    found = base.where(contact_id: contact_ids(base)).or(base.where(id: last_message_matches(ids)))
    found = found.or(base.where(display_id: number)) if number
    scope.where(id: found.select(:id))
  end

  private

  def like
    "%#{ActiveRecord::Base.sanitize_sql_like(@text)}%"
  end

  def digits
    @digits ||= @text.gsub(/\D/, '')
  end

  # A whole number, with or without "#": the conversation number.
  def number
    return @number if defined?(@number)

    @number = @text.match?(/\A#?\d{1,9}\z/) ? digits.to_i : nil
  end

  def contact_ids(base)
    contacts = Contact.where(id: base.select(:contact_id))
    found = contacts.where('contacts.name ILIKE :like OR contacts.email ILIKE :like', like: like)
    found = found.or(contacts.where('contacts.phone_number LIKE ?', "%#{digits}%")) if digits.length >= MIN_PHONE_DIGITS
    found.select(:id)
  end

  # The last message of the customer of each conversation, as the card's preview.
  def last_message_matches(ids)
    incoming = Message.unscope(:order).where(conversation_id: ids, message_type: :incoming, private: false)
    last_ids = incoming.group(:conversation_id).select(Message.arel_table[:id].maximum)
    Message.unscope(:order).where(id: last_ids).where('messages.content ILIKE ?', like).select(:conversation_id)
  end
end
