# What the AI could not answer, in one short line for people ("O que a IA não
# conseguiu responder"): shown in the Central de alertas, in the notice of a
# quiet conversation and in "Devolver à IA com orientação".
#
# The AI writes it in the handoff and open_case tools (question:). An older
# alert, or a call without it, takes the first sentence of the summary, cut with
# "…" (the first question in it, when there is one). Only summaries the AI wrote
# count: the others hold codes or fixed texts. No AI call is made here.
#
# No personal data: e-mails and long numbers (phones, documents) are masked.
module Crm::AiAgents::PendingQuestion
  MAX = 140
  # Handoffs whose summary describes what the customer asked.
  SUMMARY_REASONS = %w[requested_by_ai customer_asked case_escalated].freeze
  MASK = '***'.freeze
  EMAIL = /[[:alnum:]._%+-]+@[[:alnum:]-]+(?:\.[[:alnum:]-]+)+/
  # A run of digits with the usual separators; masked from 8 digits on.
  NUMBER = /\+?\(?\d[\d\s().-]{5,}\d/
  SENTENCE_END = /(?<=[.!?…])\s+/

  module_function

  # The line to keep: squished, masked and at most MAX characters; nil when blank.
  def clean(text)
    line = mask(text.to_s.squish)
    line.truncate(MAX, separator: ' ', omission: '…').presence
  end

  def for_handoff(handoff)
    return clean(handoff.pending_question) if handoff.pending_question.present?
    return unless SUMMARY_REASONS.include?(handoff.reason)
    return if fixed_summary?(handoff.summary)

    clean(first_sentence(handoff.summary))
  end

  # A case always has its short title.
  def for_case(support_case)
    clean(support_case.pending_question.presence || support_case.title)
  end

  def first_sentence(text)
    sentences = text.to_s.strip.split(SENTENCE_END).map(&:squish).compact_blank
    sentences.find { |sentence| sentence.end_with?('?') } || sentences.first
  end

  def mask(text)
    text.gsub(EMAIL, MASK).gsub(NUMBER) { |match| match.count('0-9') >= 8 ? MASK : match }
  end

  # The text Crm::AiAgents::PromiseCheck writes says nothing of the customer.
  def fixed_summary?(summary)
    I18n.available_locales.any? { |locale| summary.to_s.strip == I18n.t('crm_ai_agents.handoff.promised_summary', locale: locale) }
  end
end
