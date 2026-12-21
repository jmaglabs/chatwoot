# Keeps the situation of a lead in step with one of its cards, always from what
# the card is now, so running it twice or late gives the same result:
#
# - a card in the won stage makes the lead a customer;
# - a card in the lost stage loses an open lead, only when the contact has no
#   other open or won card;
# - a card that leaves that stage undoes only what it had done itself.
class Crm::Leads::CardSync
  # Meanings of a lost stage that already tell why. The others use the stage name.
  LOST_REASONS = { 'no_response' => 'no_answer', 'gave_up' => 'not_interested' }.freeze

  def initialize(task)
    @task = task
  end

  def perform
    return unless AccountModules.enabled?(@task.account, 'crm_leads')

    CrmLeadMark.set_by_card(@task).find_each { |mark| undo(mark) unless still_holds?(mark) }
    apply
  end

  private

  # Who put the card where it is, when a person did.
  def mover
    @mover ||= @task.stage_changes.last&.user
  end

  def still_holds?(mark)
    mark.contact_id == @task.contact_id && (mark.customer? ? @task.stage.won? : @task.stage.lost?)
  end

  def undo(mark)
    other_won_card = CrmTask.won.where(contact_id: mark.contact_id).where.not(id: @task.id).order(:closed_at, :id).first
    return mark.update!(status_task: other_won_card) if mark.customer? && other_won_card

    mark.undo_card_status!(user: mover)
  end

  def apply
    mark = CrmLeadMark.active.find_by(contact_id: @task.contact_id) if @task.contact_id
    return if mark.nil?

    if @task.stage.won?
      mark.change_status!('customer', user: mover, task: @task)
    elsif @task.stage.lost? && mark.open_lead? && !other_cards?
      mark.change_status!('lost', user: mover, task: @task, **lost_reason)
    end
  end

  def other_cards?
    cards = CrmTask.where(contact_id: @task.contact_id).where.not(id: @task.id)
    cards.open_tasks.or(cards.where(id: CrmTask.won.where(contact_id: @task.contact_id).select(:id))).exists?
  end

  def lost_reason
    known = LOST_REASONS[@task.stage.meaning]
    known ? { lost_reason: known } : { lost_reason: 'other', lost_reason_text: @task.stage.name }
  end
end
