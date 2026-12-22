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

  # The provider of the Equipe de IA: the choice for AI without an agent
  # ("Funções sem agente"); when the account set none, the provider of its first
  # active AI agent with a key. nil when there is none (the AI is not set up).
  def provider_for(account)
    agentless = Crm::Ai::AccountProvider.without_agent(account)
    return agentless if agentless.configured?

    CrmAiAgent.where(account_id: account.id).order(:id).each do |agent|
      provider = Crm::Ai::AccountProvider.for_agent(agent)
      return provider if provider.configured?
    end
    nil
  end

  def client(account, source: nil, conversation: nil)
    provider = provider_for(account)
    Crm::Ai::Client.new(account: account, feature: FEATURE, source: source, conversation: conversation,
                        provider: provider || Crm::Ai::AccountProvider.without_agent(account))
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
