module AutoAssignmentHandler
  extend ActiveSupport::Concern
  include Events::Types

  included do
    before_save :run_legacy_auto_assignment, unless: :new_record?
    before_save :keep_team_queue
    after_save :run_auto_assignment
    # Set for one save that opens a conversation a person just answered (Conversations::OpenOnHumanReply):
    # it is with that person, so the automatic assignment does not give it to someone else.
    attr_accessor :skip_auto_assignment
    # Set for the one save in which a person passes it to a team (Crm::AttendanceHandover, bulk action and
    # macro): it waits in the queue until somebody takes it.
    attr_accessor :joins_team_queue

    # Not waiting in the queue of a team (see keep_team_queue).
    scope :not_waiting_for_team, -> { where('(conversations.additional_attributes ->> ?) IS NULL', AutoAssignmentHandler::TEAM_QUEUE_KEY) }
  end

  # In additional_attributes: while it is there, no automatic assignment chooses who gets the conversation.
  TEAM_QUEUE_KEY = 'waiting_for_team'.freeze

  def waiting_for_team?
    additional_attributes.to_h[TEAM_QUEUE_KEY].present?
  end

  private

  # Legacy (V1) assignment for status changes runs inside the same save, so status and
  # assignee commit as one change-set; a follow-up save would reset saved_changes and
  # hide the status change from the after_commit callbacks (no conversation.opened).
  def run_legacy_auto_assignment
    return unless status_changed? && open?
    return if inbox.auto_assignment_v2_enabled?
    return if will_save_change_to_assignee_id? && assignee_id.present?
    return unless should_run_auto_assignment?

    AutoAssignment::AgentAssignmentService.new(conversation: self, allowed_agent_ids: legacy_allowed_agent_ids).assign_under_lock
  end

  # Somebody took it, it left the team or it is over: it stops waiting.
  def keep_team_queue
    joins = joins_team_queue
    self.joins_team_queue = nil
    waits = (joins || waiting_for_team?) && nobody_has_it? && team_id.present? && !resolved?
    return if waits.present? == waiting_for_team?

    others = additional_attributes.to_h.except(TEAM_QUEUE_KEY)
    self.additional_attributes = waits ? others.merge(TEAM_QUEUE_KEY => true) : others
  end

  def nobody_has_it?
    assignee_id.blank? && assignee_agent_bot_id.blank?
  end

  def run_auto_assignment
    # Assignment V2: Also trigger assignment when conversation is resolved or snoozed,
    # bypassing the open-only condition so the AssignmentJob can redistribute capacity.
    return unless conversation_status_changed_to_open? || conversation_status_changed_to_resolved_or_snoozed?
    return unless should_run_auto_assignment?

    if inbox.auto_assignment_v2_enabled?
      # Enqueue after commit so the job's scan can see this conversation.
      inbox_id = inbox.id
      ActiveRecord.after_all_transactions_commit do
        AutoAssignment::AssignmentJob.enqueue_for_inbox(inbox_id)
      end
    elsif saved_change_to_id?
      # Legacy (V1) assignment for new conversations stays post-save: their status is only
      # finalized by before_create callbacks, which run after before_save.
      AutoAssignment::AgentAssignmentService.new(conversation: self, allowed_agent_ids: legacy_allowed_agent_ids).perform
    end
  end

  def legacy_allowed_agent_ids
    # If conversation has a team, only consider team members for assignment
    team_id.present? ? team_member_ids_with_capacity : inbox.member_ids_with_assignment_capacity
  end

  def conversation_status_changed_to_resolved_or_snoozed?
    inbox.auto_assignment_v2_enabled? && saved_change_to_status? && (resolved? || snoozed?)
  end

  def team_member_ids_with_capacity
    return [] if team.blank? || team.allow_auto_assign.blank?

    inbox.member_ids_with_assignment_capacity & team.members.ids
  end

  # A bot has it, or it waits in the queue of a team.
  def held_from_auto_assignment?
    assignee_agent_bot_id.present? || waiting_for_team?
  end

  def should_run_auto_assignment?
    return false if skip_auto_assignment || joins_team_queue
    return false unless inbox.enable_auto_assignment?
    # Assignment V2: Resolved/snoozed conversations still have an assignee, so bypass the
    # assignee-blank check below. The AssignmentJob needs to run to rebalance assignments.
    return true if conversation_status_changed_to_resolved_or_snoozed?
    return false if held_from_auto_assignment?

    # run only if assignee is blank or doesn't have access to inbox
    assignee.blank? || inbox.members.exclude?(assignee)
  end
end
