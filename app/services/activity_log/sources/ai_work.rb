# Trabalho da IA: the background work (readings, ratings, reviews), what the agents of the Equipe de IA did, the
# actions in the conversations and what people decided about the suggestions.
class ActivityLog::Sources::AiWork < ActivityLog::Sources::Base
  # Told by other rows: a case is in Atendimento; cards and follow-ups are in Vendas.
  ACTIONS = %w[create_reminder add_label].freeze

  def all
    [background_runs, team, team_settings, team_decisions, actions, suggestions]
  end

  private

  def background_runs
    source('ai_background', scoped(CrmAiBackgroundRun), at: :started_at, nobody: :ai) do |run|
      row('ai_background', ai, work: run.kind, status: run.display_status, conversations: run.details['conversations'].to_i,
                               calls: run.details['calls'].to_i, processed: run.items_processed, created: run.items_created,
                               date: run.details['date'].presence, run_id: run.id)
    end
  end

  def team
    source('ai_team', scoped(CrmAiTeamActivity).where.not(kind: 'settings'), nobody: :ai, includes: [:user]) do |activity|
      row("ai_team_#{activity.kind}", ai, team_data(activity).merge(asked_by: activity.user&.available_name))
    end
  end

  def team_settings
    source('ai_team_settings', scoped(CrmAiTeamActivity).where(kind: 'settings'), user: :user_id, includes: [:user]) do |activity|
      row('ai_team_settings', person_or_automation(activity.user), team_data(activity))
    end
  end

  def team_decisions
    scope = scoped(CrmAiTeamActivity).where.not(decided_at: nil).where.not(decided_by_id: nil)
    source('ai_team_decision', scope, at: :decided_at, user: :decided_by_id, nobody: nil, includes: [:decided_by]) do |activity|
      row(activity.status == 'rejected' ? 'ai_team_rejected' : 'ai_team_approved', person(activity.decided_by), team_data(activity))
    end
  end

  # The summary of a note (@IA in a conversation) is what the person wrote in it, so it stays there.
  def team_data(activity)
    { agent_kind: activity.agent_kind, summary: activity.kind == 'note' ? nil : activity.summary.presence, status: activity.status }
  end

  def actions
    scope = scoped(CrmAiActionEvent).where(action: ACTIONS)
    source('ai_action', scope, agent: :crm_ai_agent_id, nobody: :ai) do |action|
      row("ai_#{action.action}", ai(agents[action.crm_ai_agent_id]), conversation_data(action_conversations[action.conversation_id]))
    end
  end

  # The actions keep only the ids.
  def agents
    @agents ||= scoped(CrmAiAgent).index_by(&:id)
  end

  def action_conversations
    @action_conversations ||= Hash.new { |list, id| list[id] = id && scoped(Conversation).includes(:contact, :inbox).find_by(id: id) }
  end

  def suggestions
    scope = scoped(CrmKnowledgeSuggestion).where(status: %w[approved rejected]).where.not(reviewed_at: nil)
    source('suggestion', scope, at: :reviewed_at, user: :reviewed_by_id, includes: [:reviewed_by]) do |suggestion|
      row("suggestion_#{suggestion.status}", person_or_automation(suggestion.reviewed_by), suggestion_kind: suggestion.kind, title: suggestion.title)
    end
  end
end
