# What the configuration tools show. Built field by field, so that nothing new of a record (a key, a
# contact, the text of a customer) goes out by accident.
module Mcp::AiAgents::Presenter
  # Steps that are tools too: the trail keeps them apart from the actions.
  ENDING_TOOLS = { 'handoff' => 'handoff', 'transfer' => 'transfer_to_agent' }.freeze

  module_function

  def agent_summary(agent)
    {
      id: agent.id, name: agent.name, role: agent.role, on: agent.enabled, provider: agent.provider, model: agent.model,
      inboxes: agent.inboxes.sort_by(&:id).map { |inbox| inbox.slice(:id, :name) },
      published_version: agent.published_version, has_draft: agent.draft.present?,
      draft_saved_by: author(agent.draft_saved_by, agent.draft_mcp_access), updated_at: agent.updated_at.iso8601
    }
  end

  def agent(agent)
    published = Crm::AiAgents::Config.of(agent)
    draft = agent.draft.present? ? Crm::AiAgents::Config.without_gone(agent, agent.draft) : nil
    agent_summary(agent).merge(
      revision: Crm::AiAgents::Versions.revision(agent),
      published: published,
      draft: draft,
      draft_changes: draft ? Crm::AiAgents::Config.changed_fields(published, draft) : [],
      draft_saved_at: agent.draft_saved_at&.iso8601,
      # Somebody published another configuration after the draft was started.
      draft_outdated: draft ? agent.draft_base_version != agent.published_version : false
    )
  end

  def version(version)
    { number: version.number, source: version.source, saved_by: author(version.user, version.mcp_access), created_at: version.created_at.iso8601 }
  end

  def author(user, access)
    return "#{access.name} (external AI)" if access

    user&.name
  end

  def test(report)
    report.slice(:agent_id, :agent_name, :reply, :handoff, :transfer, :actions, :error, :model, :input_tokens, :output_tokens, :cost_cents,
                 :latency_ms).merge(cost_currency: currency)
  end

  def run(run, deliveries)
    {
      id: run.id, kind: run.kind, outcome: run.outcome, problem: run.current_problem, reason: run.ending_reason,
      failed: deliveries.failed?(run),
      # channel_error is what the channel wrote: it may name the customer.
      delivery: deliveries.for(run)&.except(:channel_error),
      agent_id: run.crm_ai_agent_id, agent_name: run.agent_name, inbox_name: run.conversation.inbox&.name,
      tools_used: tools_used(run),
      created_at: run.created_at.iso8601, finished_at: run.finished_at&.iso8601,
      input_tokens: run.input_tokens, output_tokens: run.output_tokens, cost_cents: run.cost_cents.to_f, cost_currency: currency(run)
    }
  end

  def tools_used(run)
    run.steps.filter_map { |step| step['action'] || ENDING_TOOLS[step['type']] }.uniq
  end

  # Costs are in reais until Crm::Ai::Pricing has a currency.
  def currency(run = nil)
    run.try(:cost_currency) || (Crm::Ai::Pricing.const_defined?(:CURRENCY) ? Crm::Ai::Pricing.const_get(:CURRENCY) : 'BRL')
  end

  def article_summary(item)
    { id: item.id, title: item.title, on: item.active, source: item.source, characters: item.content.length,
      written_by: item.mcp_access && author(nil, item.mcp_access), replaces_article_id: item.replaces_id,
      updated_at: item.updated_at.iso8601 }.compact
  end

  def article(item)
    article_summary(item).merge(content: item.content, revision: article_revision(item))
  end

  def article_revision(item)
    Digest::SHA256.hexdigest([item.id, item.title, item.content, item.active, item.updated_at.to_f].to_json).first(16)
  end
end
