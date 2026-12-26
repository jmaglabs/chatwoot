# Keeps every save of a conversation inside "Conversa nova nasce pendente"
# (Conversations::PendingRule), whatever changes it: screen, API, macro,
# automation, bulk action, bot or AI. Does nothing in the accounts without it.
module PendingRuleHandler
  extend ActiveSupport::Concern

  included do
    before_validation :apply_pending_rule, on: :update
    validate :refuse_status_against_pending_rule, on: :update
    after_validation { @back_to_pending = false }
  end

  # The customer wrote again in a resolved conversation: it starts over.
  def return_to_pending!
    @back_to_pending = true
    update!(status: :pending, assignee: nil)
  end

  # Brought snoozed from another system (additional_attributes 'import') and never
  # taken here: for the team it is a new conversation when the customer writes.
  def imported_with_nobody?
    snoozed? && assignee_id.blank? && additional_attributes&.dig('import').present? && Conversations::PendingRule.applies_to?(self)
  end

  # Who opens a pending conversation takes it, also when the system had chosen
  # someone; a resolved one goes to who reopens it only when nobody has it.
  def take_on_opening
    return unless pending? || (resolved? && assignee_id.blank?)
    return unless Conversations::PendingRule.person_acting? && Conversations::PendingRule.applies_to?(self)

    self.assignee = Current.user
  end

  private

  def apply_pending_rule
    return unless will_save_change_to_status? || will_save_change_to_assignee_id?
    return unless Conversations::PendingRule.applies_to?(self)

    if just_taken?
      self.status = :open
    elsif opened_by_nobody?
      wait_for_person
    end
  end

  def just_taken?
    pending? && status_in_database == 'pending' && will_save_change_to_assignee_id? && taken_by_person?
  end

  def opened_by_nobody?
    open? && status_in_database.in?(%w[pending resolved]) && !taken_by_person?
  end

  def taken_by_person?
    assignee_id.present? && Conversations::PendingRule.person_acting?
  end

  # The system tried to open it with nobody taking it.
  def wait_for_person
    @back_to_pending = true
    self.assignee = nil if status_in_database == 'resolved' && !will_save_change_to_assignee_id?
    self.status = :pending
  end

  # A team that leaves the assignee out gives the conversation to nobody: it still waits to be taken.
  def hold_without_assignee
    return unless open? && status_in_database == 'pending' && assignee_id.blank?

    self.status = :pending if Conversations::PendingRule.applies_to?(self)
  end

  def refuse_status_against_pending_rule
    return unless will_save_change_to_status? && Conversations::PendingRule.applies_to?(self)

    errors.add(:base, I18n.t('conversations.pending_rule.no_return')) if pending? && !@back_to_pending
    errors.add(:base, I18n.t('conversations.pending_rule.take_before_snooze')) if snoozed? && status_in_database == 'pending'
  end

  # nil unless the rule decides the status of a new conversation.
  def determine_status_by_pending_rule
    return if resolved? || snoozed?
    return self.status = :open if taken_by_person?

    self.status = :pending
    set_agent_bot_assignee if campaign&.sender_id.nil? && inbox.bot_answers?(contact)
  end

  # Passed on by the AI or a bot: it waits for a person and they stay quiet.
  def hold_for_team(dispatch_event:)
    update!(ai_assignee: nil, waiting_since: waiting_since || Time.current)
    return true unless dispatch_event

    CrmAiHandoff.create!(account_id: account_id, conversation: self, reason: 'chatbot', status: 'open') unless CrmAiHandoff.paused_for?(self)
    dispatch_bot_handoff_event
    true
  end
end
