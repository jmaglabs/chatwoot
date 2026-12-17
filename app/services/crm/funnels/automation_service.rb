# Opt-in funnel automations. Every write runs with Current.executed_by set to
# the funnel, so the events it causes carry the funnel as performer. The
# handlers skip events performed by a funnel where a loop could start
# (task done -> resolve conversation -> win task -> ...), and every step also
# checks the current state before acting.
class Crm::Funnels::AutomationService
  # 1 + 2: new conversation in a linked inbox -> card in the first open stage.
  def conversation_created(conversation)
    funnels = CrmFunnel.where(account_id: conversation.account_id, auto_create_tasks: true)
                       .where(id: CrmFunnelInbox.where(inbox_id: conversation.inbox_id).select(:funnel_id))
    funnels.find_each { |funnel| safely(funnel) { create_task(funnel, conversation) } }
  end

  # 5: conversation resolved -> open cards of the conversation go to the won stage.
  def conversation_resolved(conversation, performed_by: nil)
    return if performed_by.is_a?(CrmFunnel)

    CrmTask.open_tasks.where(conversation_id: conversation.id).includes(:funnel).find_each do |task|
      funnel = task.funnel
      next unless funnel.win_task_on_conversation_resolved

      won_stage = funnel.won_stage
      next if won_stage.blank?

      safely(funnel) { as_funnel(funnel) { task.place!(won_stage, 0) } }
    end
  end

  # 3: card got an assignee -> assign the conversation when it has nobody yet.
  def task_assigned(task)
    funnel = task.funnel
    conversation = task.conversation
    agent = task.assignee
    return unless funnel.auto_assign_conversation && conversation.present? && agent.present?
    return if conversation.assignee_id.present?
    return unless conversation.inbox.assignable_agents.include?(agent)

    safely(funnel) { as_funnel(funnel) { conversation.update!(assignee: agent) } }
  end

  # 4: card entered a won/lost stage -> resolve the conversation.
  # Cards closed by an AI agent leave the conversation open: resolving it here
  # would drop the AI reply still in the queue, release a handoff the agent just
  # made or silence the agent that just received a transfer. A person resolves it.
  def task_closed(task, performed_by: nil)
    return if performed_by.is_a?(CrmFunnel) || ai_agent?(performed_by)

    funnel = task.funnel
    conversation = task.conversation
    return unless funnel.resolve_conversation_on_task_done && conversation.present? && task.stage.closing?
    return if conversation.resolved?

    safely(funnel) { as_funnel(funnel) { conversation.update!(status: :resolved) } }
  end

  # A lead rule marked the contact -> conversation in the inbox chosen in the
  # rule (no message is sent) and card in the chosen stage, with the chosen
  # assignee or the funnel round robin. Without a conversation the card points
  # to the contact.
  def contact_marked_as_lead(rule, contact, conversation)
    conversation = rule_conversation(rule, contact, conversation)
    funnel = rule.funnel
    return if funnel.blank? || !AccountModules.enabled?(contact.account, 'crm_funnels')
    return if conversation.nil? && funnel.tasks.open_tasks.exists?(contact_id: contact.id)

    safely(funnel) do
      create_task(funnel, conversation, stage: rule.target_stage, contact: contact, assignee: rule_assignee(rule, funnel))
    end
  end

  private

  def ai_agent?(performer)
    performer.is_a?(AgentBot) && CrmAiAgent.exists?(agent_bot_id: performer.id)
  end

  def create_task(funnel, conversation, stage: funnel.first_open_stage, contact: nil, assignee: nil)
    return if stage.blank? || (conversation && funnel.tasks.exists?(conversation_id: conversation.id))

    as_funnel(funnel) do
      task = funnel.tasks.new(account_id: funnel.account_id, conversation: conversation, title: task_title(conversation, contact))
      task.contact = contact if conversation.nil?
      task.assignee = assignee || (funnel.next_round_robin_assignee! if funnel.auto_assign_task)
      task.place!(stage, 0)
    end
  end

  # The conversation where the contact talked, unless the rule chose another
  # inbox. When that inbox cannot hold one, the card keeps the first one.
  def rule_conversation(rule, contact, conversation)
    inbox = rule.target_inbox
    return conversation if inbox.blank? || conversation&.inbox_id == inbox.id

    Crm::Leads::ConversationOpener.new(contact, inbox).perform || conversation
  end

  # Someone removed from the funnel (or the account) falls back to the round robin.
  def rule_assignee(rule, funnel)
    rule.assignee if rule.assignee.present? && funnel.assignable_user?(rule.assignee)
  end

  def task_title(conversation, contact)
    return Crm::Funnels::TaskTitle.for(conversation) if conversation

    (contact.name.presence || contact.phone_number.presence || contact.email.presence || "##{contact.id}").squish.truncate(255)
  end

  def as_funnel(funnel)
    previous = Current.executed_by
    Current.executed_by = funnel
    yield
  ensure
    Current.executed_by = previous
  end

  def safely(funnel)
    yield
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    Rails.logger.warn("[CRM funnels] automation skipped for funnel #{funnel.id}: #{e.message}")
  end
end
