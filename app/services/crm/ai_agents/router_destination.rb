# Takes the card of the conversation to the destination stage of the intent the
# router has just chosen (CrmAiRouterIntent#destination_stage), before the agent
# answers. Same path as the move_card action: CrmTask#place!.
#
#   Crm::AiAgents::RouterDestination.new(conversation, stage).apply  # => 'moved'
#
# result:
#   created   the conversation had no card in that funnel
#   moved     the card was in an earlier stage of the same funnel
#   already   the card is already there: nothing to say
#   ahead     the card is in a later stage: a card never goes back
#   closed    the card of that funnel was won or lost: it stays closed
#   failed    the card could not be written; the agent answers anyway
# Cards of other funnels are left as they are.
class Crm::AiAgents::RouterDestination
  def initialize(conversation, stage)
    @conversation = conversation
    @stage = stage
  end

  def apply
    task = @stage.funnel.tasks.includes(:stage).find_by(conversation_id: @conversation.id)
    (task && kept(task)) || place(task)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[CRM AI agents] router destination failed for conversation #{@conversation.id}: #{e.class}")
    'failed'
  end

  def label
    "#{@stage.funnel.name} › #{@stage.name}"
  end

  private

  # Why the card stays where it is, if it does.
  def kept(task)
    return 'closed' unless task.open?
    return 'already' if task.stage_id == @stage.id

    'ahead' if ([task.stage.position, task.stage.id] <=> [@stage.position, @stage.id]).positive?
  end

  def place(task)
    created = task.nil?
    task ||= @stage.funnel.tasks.new(account_id: @conversation.account_id, conversation: @conversation,
                                     title: Crm::Funnels::TaskTitle.for(@conversation))
    task.place!(@stage, 0)
    created ? 'created' : 'moved'
  end
end
