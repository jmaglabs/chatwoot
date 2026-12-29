# Vendas: cards of the funnels, leads, follow-ups, funnel campaigns and notes of the contacts.
class ActivityLog::Sources::Sales < ActivityLog::Sources::Base
  # A card the AI moved keeps no author: its action, saved in the same moment for the same conversation, tells it.
  MOVED_BY_AI = <<~SQL.squish.freeze
    EXISTS (
      SELECT 1 FROM crm_ai_action_events moves INNER JOIN crm_tasks ON crm_tasks.conversation_id = moves.conversation_id
      WHERE crm_tasks.id = crm_task_stage_changes.task_id AND moves.account_id = crm_task_stage_changes.account_id
        AND moves.action = 'move_card'
        AND moves.created_at BETWEEN crm_task_stage_changes.changed_at - INTERVAL '5 seconds' AND crm_task_stage_changes.changed_at + INTERVAL '30 seconds'
    )
  SQL
  STARTED_BY_AI = 'ai_agent'.freeze
  ENDED_BY_AI = 'cancelled_by_ai'.freeze

  def all
    [cards, leads, unmarked_leads, lead_changes, followups, ended_followups, campaigns, contact_notes]
  end

  private

  def cards
    authors = {
      ai: ->(list, id) { id ? list.none : list.where(user_id: nil).where(MOVED_BY_AI) },
      automation: ->(list, _id) { list.where(user_id: nil).where.not(MOVED_BY_AI) }
    }
    source('card', scoped(CrmTaskStageChange), at: :changed_at, user: :user_id, who: authors, select: { moved_by_ai: MOVED_BY_AI },
                                               includes: [:user, :funnel, :from_stage, :to_stage, :task]) do |change|
      row(card_kind(change), person(change.user) || (change.moved_by_ai ? ai : ActivityLog::Actor.automation), card_data(change))
    end
  end

  def card_data(change)
    { task_id: change.task_id, task_title: change.task&.title, funnel_id: change.funnel_id, funnel_name: change.funnel&.name,
      from: change.from_stage&.name, to: change.to_stage&.name }
  end

  def card_kind(change)
    return 'task_won' if change.to_stage&.won?
    return 'task_lost' if change.to_stage&.lost?

    change.from_stage_id.nil? ? 'task_created' : 'task_moved'
  end

  def leads
    source('lead', scoped(CrmLeadMark), at: :marked_at, user: :marked_by_id, includes: [:contact, :marked_by]) do |mark|
      row('lead_marked', person_or_automation(mark.marked_by), lead_data(mark))
    end
  end

  def unmarked_leads
    source('lead_unmarked', scoped(CrmLeadMark).where.not(unmarked_at: nil), at: :unmarked_at, user: :unmarked_by_id,
                                                                             includes: [:contact, :unmarked_by]) do |mark|
      row('lead_unmarked', person_or_automation(mark.unmarked_by), lead_data(mark))
    end
  end

  def lead_data(mark)
    { contact_id: mark.contact_id, contact_name: mark.contact&.name.presence, origin: mark.origin, origin_name: mark.origin_name }
  end

  def lead_changes
    source('lead_change', scoped(CrmLeadChange), at: :changed_at, user: :user_id, includes: [:contact, :user, :task]) do |change|
      row("lead_#{change.field}_changed", person_or_automation(change.user),
          contact_id: change.contact_id, contact_name: change.contact&.name.presence, from: change.from_value, to: change.to_value,
          reason: change.reason, reason_text: change.reason_text, task_title: change.task&.title)
    end
  end

  def followups
    source('followup', scoped(CrmFollowupRun), user: :started_by_id, who: reason_authors(:started_by_id, :start_reason, STARTED_BY_AI),
                                               includes: [:flow, :started_by, WHERE]) do |run|
      row('followup_started', person(run.started_by) || by_reason(run.start_reason, STARTED_BY_AI), followup_data(run, run.start_reason))
    end
  end

  def ended_followups
    scope = scoped(CrmFollowupRun).where.not(ended_at: nil)
    source('followup_ended', scope, at: :ended_at, who: reason_authors(nil, :end_reason, ENDED_BY_AI), includes: [:flow, WHERE]) do |run|
      row('followup_ended', by_reason(run.end_reason, ENDED_BY_AI), status: run.status, **followup_data(run, run.end_reason))
    end
  end

  def reason_authors(user, reason, by_ai)
    unsigned = ->(scope) { user ? scope.where(user => nil) : scope }
    { ai: ->(scope, id) { id ? scope.none : unsigned.call(scope).where(reason => by_ai) },
      automation: ->(scope, _id) { unsigned.call(scope).where("#{reason} IS DISTINCT FROM ?", by_ai) } }
  end

  def by_reason(reason, by_ai)
    reason == by_ai ? ai : ActivityLog::Actor.automation
  end

  def followup_data(run, reason)
    { flow_id: run.flow_id, name: run.flow&.name, reason: reason, **conversation_data(run.conversation) }
  end

  def campaigns
    scope = scoped(CrmCampaign).where.not(started_at: nil)
    source('campaign', scope, at: :started_at, user: :started_by_id, includes: [:started_by]) do |campaign|
      row('campaign_started', person_or_automation(campaign.started_by), name: campaign.name, count: campaign.recipients_count)
    end
  end

  def contact_notes
    source('contact_note', scoped(Note), user: :user_id, includes: [:user, :contact]) do |note|
      row('contact_note', person_or_automation(note.user), contact_id: note.contact_id, contact_name: note.contact&.name.presence)
    end
  end
end
