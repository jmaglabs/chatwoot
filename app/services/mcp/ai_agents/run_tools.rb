# Tools of Mcp::AiAgents::Tools for what the agents did (CrmAiRun). Codes, names an administrator
# gave, tokens and cost: never text, name or contact of a customer.
module Mcp::AiAgents::RunTools
  PER_PAGE = 25

  private

  def runs
    CrmAiRun.where(account_id: @account.id).includes(:crm_ai_agent, conversation: :inbox)
  end

  def tool_list_ai_runs
    page = (@args['page'] || 1).clamp(1, 1_000)
    rows = filtered_runs.recent_first.offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    shown = rows.first(PER_PAGE)
    deliveries = Crm::AiAgents::RunDeliveries.new(shown)
    { runs: shown.map { |run| Mcp::AiAgents::Presenter.run(run, deliveries) }, next_page: rows.size > PER_PAGE ? page + 1 : nil }
  end

  def filtered_runs
    rows = runs
    rows = rows.where(crm_ai_agent_id: agent.id) if @args.key?('agent_id')
    rows = rows.where(created_at: @args['days'].days.ago..) if @args['days']
    @args['failures_only'] ? rows.with_failure : rows
  end

  def tool_get_ai_run
    run = runs.find_by(id: @args['run_id'])
    raise Mcp::Tools::Error, 'Run not found. See list_ai_runs.' if run.nil?

    Mcp::AiAgents::Presenter.run(run, Crm::AiAgents::RunDeliveries.new([run])).merge(steps: run.steps)
  end
end
