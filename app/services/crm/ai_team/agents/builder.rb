# Criador de agentes: helps a person create an AI agent of attendance (the ones
# of the "Agentes de IA" menu) from a description in plain words, and adjust
# the ones that exist ("Crie um agente para tirar dúvidas de preço",
# "Ajuste o agente Vendas para ser mais formal").
#
# One call to the AI of the account per request reads what the person wrote
# and what the account has (Crm::AiTeam::Builder::Context: agents, inboxes,
# teams, titles of the articles, providers with a key) and answers one of:
#   ask     a question about what is missing (at most a few, then it proposes);
#   create  a full agent: name, instructions with the tone, when to pass to a
#           person, actions, knowledge, provider and model, hours;
#   adjust  the fields of one agent to change, shown before and after.
#
# Nothing changes without a person:
#   - creating is ALWAYS a proposal; approving creates the agent turned off
#     and without inboxes (a person links the inboxes and turns it on in the
#     screen of the agent);
#   - adjusting goes to the draft of the agent, never to the version that
#     answers customers; publishing stays a tap in the screen of the agent and
#     the earlier versions can come back. With "Age com limite" the draft is
#     saved alone, within the limits of the day and month.
# It never touches AI keys, webhooks, tools of other systems, web search or
# voice, and never writes to customers.
class Crm::AiTeam::Agents::Builder
  KIND = 'builder'.freeze
  MAX_TOKENS = 3_000
  MAX_AGENTS = 100

  # What one adjustment changes: the agent, the answer of the AI, the checked
  # fields, the lines before and after and what an approval saves.
  Change = Struct.new(:target, :data, :proposal, :items, :payload)

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, history: [])
    @question = question.to_s
    client = Crm::AiTeam.client(@account, source: agent)
    reason = Crm::AiTeam.provider_for(@account) ? client.blocked_reason : :provider_missing
    return ai_blocked(reason) if reason

    texts = Array(history).filter_map { |message| message[:content] if message[:role].to_s == 'user' } + [question.to_s]
    @context = Crm::AiTeam::Builder::Context.new(@account, texts)
    data = ask_ai(client, question, history)
    data = retarget(client, question, history, data)
    return ai_blocked(@error, status: 'error') if data.nil?

    respond(data)
  end

  private

  def agent
    @agent ||= CrmAiTeamAgent.for(@account, KIND)
  end

  def ask_ai(client, question, history)
    system = Crm::AiTeam::Builder::Prompt.system(@account, @context)
    result = client.chat(messages: history, prompt: question.to_s, system: system, temperature: 0.3, max_tokens: MAX_TOKENS)
    unless result.ok?
      @error = (result.blocked_reason || result.error_code || 'failed').to_s
      return
    end

    Crm::AiTeam::Builder::Prompt.parse(result.content).tap { |data| @error = 'invalid_answer' if data.nil? }
  end

  # The AI chose an agent to adjust that was not the one it read: once more, now with its configuration.
  def retarget(client, question, history, data)
    return data unless data && data['mode'] == 'adjust'

    chosen = @context.agents.find { |item| item.id == data['agent_id'].to_i }
    return data if chosen.nil? || chosen == @context.target

    @context.target = chosen
    ask_ai(client, question, history)
  end

  def respond(data)
    case data['mode']
    when 'create' then create_refusal || propose_create(data)
    when 'adjust' then adjust(data)
    else reply(data['question'].to_s.strip.first(2_000).presence || t('ask_more'))
    end
  end

  # --- Create ---------------------------------------------------------------

  # Why no agent can be proposed now, or nil.
  def create_refusal
    return reply(t('too_many', count: MAX_AGENTS)) if CrmAiAgent.where(account_id: @account.id).count >= MAX_AGENTS

    reply(t('no_provider'), actions: [settings_link]) if @context.ready_providers.empty?
  end

  def propose_create(data)
    proposal = Crm::AiTeam::Builder::Proposal.for_new(@account, @context, hash_of(data['agent']))
    return reply(t('invalid', errors: proposal.errors.to_sentence)) unless proposal.valid?

    inbox_ids = suggested_inboxes(data['agent'])
    items = Crm::AiTeam::Builder::Changes.new(@account, nil, proposal.config).items
    create_reply(text.create(data, proposal, inbox_ids, items), proposal.config, inbox_ids, items)
  end

  def create_reply(content, config, inbox_ids, items)
    label = t('actions.create')
    Crm::AiTeam::Reply.new(
      content: content,
      actions: [decision('approve', label, 'created'), changes_action('view_proposal', items),
                decision('reject', t('actions.reject'), 'not_created')],
      activity_kind: 'proposal', activity_status: 'proposed',
      payload: { action: 'create', approve_label: label, agent_name: config['name'], config: config, inbox_ids: inbox_ids }
    )
  end

  def suggested_inboxes(raw)
    @account.inboxes.where(id: Array(hash_of(raw)['inbox_ids']).map(&:to_i)).order(:id).ids
  end

  # --- Adjust ---------------------------------------------------------------

  def adjust(data)
    target = @context.target
    return which_agent if target.nil?

    proposal = Crm::AiTeam::Builder::Proposal.for_change(@account, @context, target, hash_of(data['changes']))
    return reply(t('invalid', errors: proposal.errors.to_sentence)) unless proposal.valid?
    return reply(t('adjust.nothing', name: text.safe(target.name))) if proposal.config.empty?

    change = change_of(target, data, proposal)
    save_alone(change) || propose_adjust(change)
  end

  def change_of(target, data, proposal)
    items = Crm::AiTeam::Builder::Changes.new(@account, @context.base_config, proposal.config).items
    payload = { action: 'adjust', agent_id: target.id, agent_name: target.name, changes: proposal.config,
                revision: Crm::AiAgents::Versions.revision(target) }
    Change.new(target, data, proposal, items, payload)
  end

  def which_agent
    names = @context.agents.first(20).map { |item| text.safe(item.name) }
    return reply(t('adjust.no_agents')) if names.empty?

    reply(t('adjust.which', list: names.join(', ')))
  end

  def propose_adjust(change)
    label = t('actions.save_draft')
    Crm::AiTeam::Reply.new(
      content: text.adjust(change, t('adjust.rules')),
      actions: [decision('approve', label, 'drafted'), changes_action('view_changes', change.items),
                agent_link(change.target), decision('reject', t('actions.reject'), 'not_drafted')],
      activity_kind: 'proposal', activity_status: 'proposed', payload: change.payload.merge(approve_label: label)
    )
  end

  # "Age com limite": the draft is saved now (it never answers customers until a
  # person publishes it). nil when a person has to approve. Counted, saved and
  # logged inside one lock, so that requests at the same moment never pass the
  # limits of the agent together.
  def save_alone(change)
    return unless may_act?

    CrmAiTeamAgent.one_at_a_time(@account, KIND) do
      save_now(change).tap { |reply| reply.activity = record(reply) } if within_limits?
    end
  rescue Crm::AiTeam::Decision::Failed
    nil
  end

  def save_now(change)
    result = Crm::AiTeam::Builder::Approval.adjust(@account, change.payload.stringify_keys, @user)
    Crm::AiTeam::Reply.new(
      content: text.adjust(change, result['notice']),
      actions: [changes_action('view_changes', change.items), agent_link(change.target)],
      activity_kind: 'action', activity_status: 'done', payload: change.payload, result: result
    )
  end

  # The row the limits count; the Central completes it with the chat it came from.
  def record(reply)
    CrmAiTeamActivity.create!(account: @account, agent_kind: KIND, user: @user, summary: @question, kind: reply.activity_kind,
                              status: reply.activity_status, payload: reply.payload, result: reply.result)
  end

  # Autonomy: "Só sugere" always proposes; "Age com limite" saves the draft alone within the limits.
  def within_limits?
    done = CrmAiTeamActivity.where(account_id: @account.id, agent_kind: KIND).counted_actions
    done.where(created_at: today..).count < agent.daily_limit &&
      done.where(created_at: Crm::Ai::Budget.new(@account).month_range.first..).count < agent.monthly_limit
  end

  def may_act?
    return false if agent.suggest_only? || !agent.enabled? || Crm::AiTeam::Catalog.autonomies(KIND).exclude?(agent.autonomy)

    !agent.business_hours_only || Crm::AiTeam.business_hours?(@account)
  end

  def today
    Time.current.in_time_zone(Crm::AiTeam.timezone(@account)).beginning_of_day
  end

  # --- Shared ---------------------------------------------------------------

  def text
    @text ||= Crm::AiTeam::Builder::Text.new(@context)
  end

  def hash_of(value)
    value.is_a?(Hash) ? value : {}
  end

  def decision(type, label, done)
    { type: type, label: label, done_label: t("decision.#{done}") }
  end

  def changes_action(label, items)
    { type: 'changes', label: t("actions.#{label}"), items: items }
  end

  def agent_link(target)
    { type: 'link', label: t('actions.open_agent'), route: 'crm_ai_agents_edit', params: { agentId: target.id } }
  end

  def settings_link
    { type: 'link', label: t('actions.open_settings'), route: 'settings_ai' }
  end

  def reply(content, actions: [])
    Crm::AiTeam::Reply.new(content: content, actions: actions)
  end

  def ai_blocked(reason, status: 'blocked')
    key = %w[provider_missing disabled over_budget].include?(reason.to_s) ? reason.to_s : 'failed'
    Crm::AiTeam::Reply.new(content: t("blocked.#{key}"), status: status, error_code: reason.to_s,
                           actions: key == 'failed' ? [] : [settings_link])
  end

  def t(key, **)
    I18n.t("crm_ai_team.builder.#{key}", **)
  end
end
