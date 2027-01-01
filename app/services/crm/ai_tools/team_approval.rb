# The answer of a turn in which an action waits for a person of the team: handed off
# like a Crm::AiTools::Toolbox::Failure, with its own texts.
Crm::AiTools::TeamApproval = Struct.new(:tool_name) do
  def ok?
    false
  end

  # Nothing went wrong in the run.
  def code; end

  def handoff_reason
    'requested_by_ai'
  end

  def summary
    I18n.t('crm_ai_agents.handoff.action_approval_summary', tool: tool_name)
  end

  def customer_message(agent)
    Crm::AiAgents.in_account_language(agent.account) { I18n.t('crm_ai_agents.handoff.action_approval') }
  end
end
