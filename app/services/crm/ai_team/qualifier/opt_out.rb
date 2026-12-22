# LGPD: a lead who got the first contact of the Equipe de IA and answers that
# they do not want to receive messages ("Não quero receber", the button of the
# template, "SAIR", "PARAR"...) goes to the Lista de bloqueio at once, so
# nothing else reaches them. Called by CrmSendStopListener for every customer
# message; does nothing for contacts the Qualificador never wrote to.
#
#   Crm::AiTeam::Qualifier::OptOut.check(message)  # => the ContactBlacklistEntry, or nil
module Crm::AiTeam::Qualifier::OptOut
  MAX_TEXT = 200
  # On the normalized text (Crm::SendStop::KeywordMatcher.normalize): lowercase, no accents or punctuation.
  PHRASES = [
    'nao quero (?:mais )?receber.*', 'nao quero mais.*', 'nao (?:me )?(?:envie|mande).*', 'me (?:tire|remova) da lista.*',
    'sair', 'parar', 'pare', 'cancelar', 'stop', 'descadastrar', 'remover', 'opt out', 'unsubscribe'
  ].freeze
  WORDS = /\A(?:#{PHRASES.join('|')})\z/

  module_function

  def check(message)
    return unless message&.incoming? && !message.private? && opt_out_text?(message.content)

    contact = contact_of(message)
    return if contact.nil?

    ContactBlacklist.add!(contact, reason: I18n.t('crm_ai_team.qualifier.opt_out_reason', locale: locale(contact)))
  end

  # The contact of a customer message, when the Qualificador wrote to them.
  def contact_of(message)
    contact = message.sender.is_a?(Contact) ? message.sender : message.conversation&.contact
    contact if contact&.account_id == message.account_id && contacted?(contact)
  end

  def contacted?(contact)
    contact.additional_attributes.to_h.dig('qualifier', 'first_contact_at').present?
  end

  def opt_out_text?(text)
    return false if text.blank? || text.length > MAX_TEXT

    Crm::SendStop::KeywordMatcher.normalize(text).match?(WORDS)
  end

  def locale(contact)
    contact.account.locale.presence || I18n.default_locale
  end
end
