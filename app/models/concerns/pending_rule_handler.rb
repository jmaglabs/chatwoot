# Keeps every save of a conversation inside "Conversa nova nasce pendente"
# (Conversations::PendingRule), whatever changes it: screen, API, macro,
# automation, bulk action, bot or AI. Does nothing in the accounts without it.
module PendingRuleHandler
  extend ActiveSupport::Concern

  included do
    before_validation :apply_pending_rule, on: :update
    validate :refuse_status_against_pending_rule, on: :update
    after_validation { @back_to_pending = false }
    after_update :attend_ai_alerts, if: :just_with_person?
  end

  # The customer wrote again in a resolved conversation, which starts over, or a
  # person gave back to the AI one nobody had taken (Crm::AiAgents::GiveBack.taken?
  # decides it before, inside the lock). Nothing else skips the rule.
  def return_to_pending!
    @back_to_pending = true
    update!(status: :pending, assignee: nil)
  end

  # Brought snoozed from another system (additional_attributes 'import') or started
  # by an automation of Instagram comments, and never taken here: for the team it
  # is a new conversation when the customer writes.
  def snoozed_with_nobody?
    return false unless snoozed? && assignee_id.blank? && Conversations::PendingRule.applies_to?(self)

    additional_attributes.to_h.values_at('import', Instagram::Comments::PrivateReplyService::STARTED_BY).any?(&:present?)
  end

  # Who opens a pending conversation takes it, also when the system had chosen
  # someone; a resolved one goes to who reopens it when nobody has it, or when
  # it was of a colleague (AttendanceHandler#take_on_reopening).
  def take_on_opening
    return take_on_reopening if resolved? && assignee_id.present?
    return unless pending? || resolved?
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

  # A person opened it, or took or assigned one already open.
  def just_with_person?
    return false unless open? && (saved_change_to_status? || saved_change_to_assignee_id?)

    taken_by_person? && Conversations::PendingRule.applies_to?(self)
  end

  # Whatever screen or API it was taken from, the AI knows a person has it, even if they leave it later.
  def attend_ai_alerts
    CrmAiHandoff.attend!(self, Current.user)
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
    return if pending? && @back_to_pending

    refusal = Conversations::PendingRule.status_refusal(self, status)
    errors.add(:base, I18n.t("conversations.pending_rule.#{refusal}")) if refusal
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
