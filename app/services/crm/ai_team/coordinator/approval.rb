# A person approved the plan of the general agent: each task goes to its agent.
module Crm::AiTeam::Coordinator::Approval
  module_function

  def run(activity, user)
    count = hand_out(activity.account, activity.payload['tasks'], user: user)
    raise Crm::AiTeam::Decision::Failed, I18n.t('crm_ai_team.coordinator.agents_gone') if count.zero?

    { 'notice' => I18n.t('crm_ai_team.coordinator.handed_out', count: count), 'link' => deliveries_link.stringify_keys }
  end

  # How many tasks were handed out: the ones whose agent still exists.
  def hand_out(account, tasks, user:, automatic: false)
    agents = CrmAiAgent.where(account_id: account.id).index_by(&:id)
    Array(tasks).count do |task|
      agent = agents[task['agent_id'].to_i]
      next false if agent.nil?

      CrmAiDelivery.hand_out!(agent, title: task['title'], request: task['request'], user: user, automatic: automatic)
    end
  end

  def deliveries_link
    { type: 'link', label: I18n.t('crm_ai_team.coordinator.actions.open_deliveries'), route: 'crm_ai_deliveries' }
  end
end
