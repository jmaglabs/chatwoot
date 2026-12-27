# Equipe de IA: agents with a job for the team (Analista, Prospector...), asked
# in the Central de IA, from the floating button or with "@IA" in a private note
# of a conversation. Everything they do or propose is logged in
# CrmAiTeamActivity; how far each may act alone is CrmAiTeamAgent#autonomy.
#
# AI calls go through Crm::Ai::Client (feature 'ai_team'), so the account key,
# its AI switch, the optional monthly budget and the usage rows apply as for
# every other AI of the account.
module Crm::AiTeam
  FEATURE = 'ai_team'.freeze
  # How many earlier messages of the chat the agent reads with a new question.
  HISTORY_MESSAGES = 8
  MAX_QUESTION = 2_000

  module_function

  # The provider of the Equipe de IA: the main AI of the account, never a choice of its
  # own (its reserves come in Crm::Ai::Client). nil when there is none (the AI is not set up).
  def provider_for(account)
    provider = Crm::Ai::AccountProvider.without_agent(account)
    provider if provider.configured?
  end

  # feature: the readers (Curador, Auditor, Treinador) record their calls under their own. They
  # too use the main AI, also in a conversation answered by an AI agent with its own.
  def client(account, source: nil, conversation: nil, feature: FEATURE)
    Crm::Ai::Client.new(account: account, feature: feature, source: source, conversation: conversation,
                        provider: Crm::Ai::AccountProvider.without_agent(account))
  end

  # Why the Equipe de IA cannot call the AI now, or nil. An agent with its own AI does not count.
  def blocked_reason(account)
    Crm::Ai::Client.account_blocked_reason(account, provider_ready: provider_for(account).present?)
  end

  # Texts for the team, in the language of the account.
  def in_account_language(account, &)
    Crm::AiAgents.in_account_language(account, &)
  end

  def timezone(account)
    ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(account)]
  end

  # 08:00 to 18:00 from Monday to Friday, in the account time zone: when an
  # agent with business_hours_only may act alone.
  def business_hours?(account, now: Time.current)
    local = now.in_time_zone(timezone(account))
    local.on_weekday? && local.hour >= 8 && local.hour < 18
  end

  # How long ago, short: "há 35 min", "há 3 h", "há 2 dias". nil without a time.
  def waited(time, now: Time.current)
    return if time.nil?

    minutes = [((now - time) / 60).floor, 0].max
    return I18n.t('crm_ai_team.waited.minutes', count: minutes) if minutes < 60
    return I18n.t('crm_ai_team.waited.hours', count: minutes / 60) if minutes < 48 * 60

    I18n.t('crm_ai_team.waited.days', count: minutes / (24 * 60))
  end
end
