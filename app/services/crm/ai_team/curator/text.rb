# Texts of the Curador de conhecimento (Central de IA), in the language of the account.
module Crm::AiTeam::Curator::Text
  module_function

  def t(key, **)
    I18n.t("crm_ai_team.curator.#{key}", **)
  end

  # US dollars from cents: "US$ 1,23" (pt) or "US$ 1.23"; below one cent, "menos de US$ 0,01".
  def money(cents)
    value = cents.to_f / 100
    return t('money_below', amount: format_usd(0.01)) if value.positive? && value < 0.01

    format_usd(value)
  end

  def format_usd(value)
    portuguese = I18n.locale.to_s.start_with?('pt')
    ActiveSupport::NumberHelper.number_to_currency(value, unit: 'US$ ', format: '%u%n', precision: 2,
                                                          separator: portuguese ? ',' : '.', delimiter: portuguese ? '.' : ',')
  end

  def link_to_suggestions
    { type: 'link', label: t('actions.open_suggestions'), route: 'crm_ai_knowledge', query: { aba: 'aprovar' } }
  end
end
