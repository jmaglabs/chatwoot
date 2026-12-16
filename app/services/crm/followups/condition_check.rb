# Answers the question of a `condition` step for the run's conversation.
class Crm::Followups::ConditionCheck
  def initialize(run, step)
    @run = run
    @step = step
    @conversation = run.conversation
  end

  def met?
    case @step['rule']
    when 'replied' then replied?
    when 'has_label' then @conversation.label_list.include?(@step['label'].to_s)
    when 'in_stage' then in_stage?
    when 'conversation_status' then @conversation.status == @step['status'].to_s
    else false
    end
  end

  private

  # The customer wrote something since the run started.
  def replied?
    @conversation.messages.incoming.where(private: false).exists?(['created_at >= ?', @run.created_at])
  end

  def in_stage?
    CrmTask.joins(:funnel).exists?(
      conversation_id: @conversation.id, account_id: @run.account_id,
      funnel_id: integer('funnel_id'), stage_id: integer('stage_id'), crm_funnels: { account_id: @run.account_id }
    )
  end

  def integer(key)
    Crm::Followups::StepsValidator.integer(@step[key])
  end
end
