# LGPD: a lead who got the first contact of the Equipe de IA and answers that
# they do not want to receive messages ("Não quero receber", the button of the
# template, "SAIR", "PARAR"...) goes to the Lista de bloqueio at once, so
# nothing else reaches them. Called by CrmSendStopListener for every customer
# message; does nothing for contacts the Qualificador never wrote to.
# A lone word that also means other things ("Cancelar", "Sair", "Parar"...)
# only counts for WORD_DAYS after the first contact: months later, a customer
# who answers "Cancelar" about an order is not asking to stop receiving.
#
#   Crm::AiTeam::Qualifier::OptOut.check(message)  # => the ContactBlacklistEntry, or nil
module Crm::AiTeam::Qualifier::OptOut
  MAX_TEXT = 200
  # On the normalized text (Crm::SendStop::KeywordMatcher.normalize): lowercase, no accents or punctuation.
  PHRASES = [
    'nao quero (?:mais )?receber.*', 'nao quero mais.*', 'nao (?:me )?(?:envie|mande).*', 'me (?:tire|remova) da lista.*',
    'descadastrar', 'opt out', 'unsubscribe'
  ].freeze
  SHORT_WORDS = %w[sair parar pare cancelar stop remover].freeze
  WORD_DAYS = 30
  CLEAR = /\A(?:#{PHRASES.join('|')})\z/
  WORD = /\A(?:#{SHORT_WORDS.join('|')})\z/

  module_function

  def check(message)
    kind = opt_out_kind(message)
    return if kind.nil?

    contact = contact_of(message)
    return if contact.nil? || (kind == :word && !recent?(contact))

    ContactBlacklist.add!(contact, reason: I18n.t('crm_ai_team.qualifier.opt_out_reason', locale: locale(contact)))
  end

  # The contact of a customer message, when the Qualificador wrote to them.
  def contact_of(message)
    contact = message.sender.is_a?(Contact) ? message.sender : message.conversation&.contact
    contact if contact&.account_id == message.account_id && contacted?(contact)
  end

  def contacted?(contact)
    first_contact_at(contact).present?
  end

  def recent?(contact)
    at = Time.zone.parse(first_contact_at(contact).to_s)
    at.present? && at >= WORD_DAYS.days.ago
  rescue ArgumentError
    false
  end

  def first_contact_at(contact)
    contact.additional_attributes.to_h.dig('qualifier', 'first_contact_at')
  end

  # For a customer message: :clear for a phrase that only means "stop", :word for a lone word that may mean other things, nil otherwise.
  def opt_out_kind(message)
    return unless customer_text?(message)

    normalized = Crm::SendStop::KeywordMatcher.normalize(message.content)
    return :clear if normalized.match?(CLEAR)

    :word if normalized.match?(WORD)
  end

  # A short public message of the customer.
  def customer_text?(message)
    message&.incoming? && !message.private? && message.content.present? && message.content.length <= MAX_TEXT
  end

  def locale(contact)
    contact.account.locale.presence || I18n.default_locale
  end
end
