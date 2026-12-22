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
  SHOWN_TEXT = 280

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, history: [])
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
    when 'create' then propose_create(data)
    when 'adjust' then adjust(data)
    else reply(data['question'].to_s.strip.first(2_000).presence || t('ask_more'))
    end
  end

  # --- Create ---------------------------------------------------------------

  def propose_create(data)
    return reply(t('too_many', count: MAX_AGENTS)) if CrmAiAgent.where(account_id: @account.id).count >= MAX_AGENTS
    return reply(t('no_provider'), actions: [settings_link]) if @context.ready_providers.empty?

    proposal = Crm::AiTeam::Builder::Proposal.for_new(@account, @context, data['agent'].is_a?(Hash) ? data['agent'] : {})
    return reply(t('invalid', errors: proposal.errors.to_sentence)) unless proposal.valid?

    inbox_ids = suggested_inboxes(data['agent'])
    items = Crm::AiTeam::Builder::Changes.new(@account, nil, proposal.config).items
    label = t('actions.create')
    Crm::AiTeam::Reply.new(
      content: create_text(data, proposal, inbox_ids, items),
      actions: [{ type: 'approve', label: label, done_label: t('decision.created') },
                { type: 'changes', label: t('actions.view_proposal'), items: items },
                { type: 'reject', label: t('actions.reject'), done_label: t('decision.not_created') }],
      activity_kind: 'proposal', activity_status: 'proposed',
      payload: { action: 'create', approve_label: label, agent_name: proposal.config['name'], config: proposal.config,
                 inbox_ids: inbox_ids }
    )
  end

  def suggested_inboxes(raw)
    ids = raw.is_a?(Hash) ? Array(raw['inbox_ids']).map(&:to_i) : []
    @account.inboxes.where(id: ids).order(:id).ids
  end

  def create_text(data, proposal, inbox_ids, items)
    lines = [t('create.title', name: markdown_safe(proposal.config['name']))]
    lines << markdown_safe(data['summary'].to_s.squish.first(400)) if data['summary'].present?
    lines << items.map { |item| "- **#{item['label']}**: #{markdown_safe(short(item['after']))}" }.join("\n")
    names = @context.inbox_names(inbox_ids)
    lines << t('create.inboxes', list: names.map { |name| markdown_safe(name) }.join(', ')) if names.any?
    lines << t('dropped', list: dropped_labels(proposal)) if proposal.dropped.any?
    lines << t('create.rules')
    lines.join("\n\n")
  end

  # --- Adjust ---------------------------------------------------------------

  def adjust(data)
    target = @context.target
    return which_agent if target.nil?

    proposal = Crm::AiTeam::Builder::Proposal.for_change(@account, @context, target, data['changes'].is_a?(Hash) ? data['changes'] : {})
    return reply(t('invalid', errors: proposal.errors.to_sentence)) unless proposal.valid?
    return reply(t('adjust.nothing', name: markdown_safe(target.name))) if proposal.config.empty?

    items = Crm::AiTeam::Builder::Changes.new(@account, @context.base_config, proposal.config).items
    payload = { action: 'adjust', agent_id: target.id, agent_name: target.name, changes: proposal.config,
                revision: Crm::AiAgents::Versions.revision(target) }
    acts_alone? ? save_now(target, data, proposal, items, payload) : propose_adjust(target, data, proposal, items, payload)
  end

  def which_agent
    names = @context.agents.first(20).map { |item| markdown_safe(item.name) }
    return reply(t('adjust.no_agents')) if names.empty?

    reply(t('adjust.which', list: names.join(', ')))
  end

  def propose_adjust(target, data, proposal, items, payload)
    label = t('actions.save_draft')
    Crm::AiTeam::Reply.new(
      content: adjust_text(target, data, proposal, items, t('adjust.rules')),
      actions: [{ type: 'approve', label: label, done_label: t('decision.drafted') },
                { type: 'changes', label: t('actions.view_changes'), items: items },
                agent_link(target),
                { type: 'reject', label: t('actions.reject'), done_label: t('decision.not_drafted') }],
      activity_kind: 'proposal', activity_status: 'proposed', payload: payload.merge(approve_label: label)
    )
  end

  # "Age com limite": the draft is saved now (it never answers customers until a person publishes it).
  def save_now(target, data, proposal, items, payload)
    result = Crm::AiTeam::Builder::Approval.adjust(@account, payload.stringify_keys, @user)
    Crm::AiTeam::Reply.new(
      content: adjust_text(target, data, proposal, items, result['notice']),
      actions: [{ type: 'changes', label: t('actions.view_changes'), items: items }, agent_link(target)],
      activity_kind: 'action', activity_status: 'done', payload: payload, result: result
    )
  rescue Crm::AiTeam::Decision::Failed
    propose_adjust(target, data, proposal, items, payload)
  end

  def adjust_text(target, data, proposal, items, closing)
    lines = [t('adjust.title', name: markdown_safe(target.name))]
    lines << markdown_safe(data['summary'].to_s.squish.first(400)) if data['summary'].present?
    lines << items.map { |item| "- **#{item['label']}**: #{change_line(item)}" }.join("\n")
    lines << t('adjust.over_draft') if @context.draft?
    lines << t('dropped', list: dropped_labels(proposal)) if proposal.dropped.any?
    lines << closing
    lines.join("\n\n")
  end

  def change_line(item)
    return t('adjust.instructions_changed', added: count(item, 'added'), removed: count(item, 'removed')) if item['lines']

    "#{markdown_safe(short(item['before'].presence || t('empty')))} → #{markdown_safe(short(item['after'].presence || t('empty')))}"
  end

  def count(item, op)
    item['lines'].count { |line| line['op'] == op }
  end

  # Autonomy: "Só sugere" always proposes; "Age com limite" saves the draft alone within the limits.
  def acts_alone?
    return false if agent.suggest_only? || !agent.enabled? || !Crm::AiTeam::Catalog.autonomies(KIND).include?(agent.autonomy)
    return false if agent.business_hours_only && !Crm::AiTeam.business_hours?(@account)

    today = Time.current.in_time_zone(Crm::AiTeam.timezone(@account)).beginning_of_day
    done = CrmAiTeamActivity.where(account_id: @account.id, agent_kind: KIND).counted_actions
    done.where(created_at: today..).count < agent.daily_limit &&
      done.where(created_at: Crm::Ai::Budget.new(@account).month_range.first..).count < agent.monthly_limit
  end

  # --- Shared ---------------------------------------------------------------

  def dropped_labels(proposal)
    proposal.dropped.map { |field| field.start_with?('knowledge') ? 'knowledge_scope' : field }.uniq
            .map { |field| t("fields.#{field}", default: field) }.join(', ')
  end

  def short(text)
    text.to_s.squish.truncate(SHOWN_TEXT)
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

  # Names and texts come from the AI and from people: never let them become links or formatting.
  def markdown_safe(text)
    text.to_s.gsub(/[\\`*_\[\]<>|#]/) { |char| "\\#{char}" }
  end

  def t(key, **)
    I18n.t("crm_ai_team.builder.#{key}", **)
  end
end
