# Central de IA: one question of a person to the Equipe de IA, in one of their
# chats. Picks the agent (the one chosen, else by the words of the question),
# checks that it is in this version, switched on and allowed by the role of
# the person, runs it, saves both messages and logs the answer.
# A part merged into another agent (the Treinador, in the Curador, Auditor e
# Treinador) answers with its own code but as that agent: its switch, who may
# ask it and its name in the answer. A question to the Curador about what the
# customers repeat goes to that part too; the answer keeps the kind of the part,
# so a schedule made from it asks the same thing again.
#
#   Crm::AiTeam::Central.new(account_user).ask(thread, 'Quantas conversas hoje?', agent_kind: nil)
#   # => the CrmAiTeamMessage of the answer
class Crm::AiTeam::Central
  class InvalidQuestion < StandardError; end

  AGENTS = {
    'analyst' => Crm::AiTeam::Agents::Analyst,
    'prospector' => Crm::AiTeam::Agents::Prospector,
    'qualifier' => Crm::AiTeam::Agents::Qualifier,
    'supervisor' => Crm::AiTeam::Agents::Supervisor,
    'organizer' => Crm::AiTeam::Agents::Organizer,
    'trainer' => Crm::AiTeam::Agents::Trainer,
    'curator' => Crm::AiTeam::Agents::Curator,
    'builder' => Crm::AiTeam::Agents::Builder,
    'coordinator' => Crm::AiTeam::Agents::Coordinator
  }.freeze
  # Buttons that decide a proposal: they carry the id of its log row.
  DECISION_ACTIONS = %w[approve reject].freeze

  def initialize(account_user)
    @account_user = account_user
    @account = account_user.account
    @user = account_user.user
  end

  def ask(thread, text, agent_kind: nil, conversation: nil)
    text = text.to_s.strip
    raise InvalidQuestion, I18n.t('crm_ai_team.errors.question_blank') if text.blank?
    raise InvalidQuestion, I18n.t('crm_ai_team.errors.question_long', count: Crm::AiTeam::MAX_QUESTION) if text.length > Crm::AiTeam::MAX_QUESTION

    history = history_of(thread)
    thread.messages.create!(account: @account, role: 'user', content: text, agent_kind: agent_kind.presence,
                            conversation_id: conversation&.id)
    thread.title_from!(text)
    kind = pick(text, agent_kind)
    reply = Crm::AiTeam.in_account_language(@account) { reply_for(kind, text, history) }
    save_answer(thread, kind, reply, conversation, text)
  end

  private

  def history_of(thread)
    thread.messages.where(status: 'ok').reorder(id: :desc).limit(Crm::AiTeam::HISTORY_MESSAGES).to_a.reverse.map do |message|
      { role: message.role, content: message.content }
    end
  end

  # The chosen agent stays even when it cannot answer (the answer says why). The
  # one picked by the words, when it is not in this version or not usable for
  # this person, gives way to the Analista.
  def pick(text, chosen)
    return part_of(chosen, text) if chosen.present?

    kind = Crm::AiTeam::Router.pick(text)
    usable = Crm::AiTeam::Catalog.usable_kinds(@account_user)
    return kind if usable.include?(Crm::AiTeam::Catalog.chat_host(kind))

    usable.include?(Crm::AiTeam::Router::DEFAULT) ? Crm::AiTeam::Router::DEFAULT : kind
  end

  # The part of the chosen agent the words of the question are for (the Treinador
  # in the Curador), else the chosen one.
  def part_of(chosen, text)
    kind = Crm::AiTeam::Router.pick(text)
    Crm::AiTeam::Catalog.chat_parts(chosen).include?(kind) ? kind : chosen
  end

  def reply_for(kind, text, history)
    unusable = unusable_reason(kind)
    return Crm::AiTeam::Reply.new(content: unusable_text(kind, unusable), status: 'blocked', error_code: unusable) if unusable

    AGENTS.fetch(kind).new(account: @account, user: @user).answer(text, history: history)
  end

  # A part answers with the switch and the permission of the agent it answers as.
  def unusable_reason(kind)
    return 'unknown_agent' unless CrmAiTeamAgent::KINDS.include?(kind)

    host = Crm::AiTeam::Catalog.chat_host(kind)
    return 'not_in_chat' unless Crm::AiTeam::Catalog.chat?(host)
    return 'coming_soon' unless Crm::AiTeam::Catalog.available?(host) && AGENTS.key?(kind)
    return 'agent_off' unless CrmAiTeamAgent.for(@account, host).switched_on?

    'not_allowed' unless Crm::AiTeam::Catalog.allowed?(@account_user, host)
  end

  def unusable_text(kind, reason)
    name = CrmAiTeamAgent::KINDS.include?(kind) ? I18n.t("crm_ai_team.agents.#{Crm::AiTeam::Catalog.chat_host(kind)}") : kind.to_s
    # The Curador is switched on and off on the Cérebro, not with the other agents.
    reason = 'agent_off_brain' if reason == 'agent_off' && Crm::AiTeam::Catalog.chat_host(kind) == 'curator'
    I18n.t("crm_ai_team.unusable.#{reason}", agent: name)
  end

  def save_answer(thread, kind, reply, conversation, question)
    agent_kind = CrmAiTeamAgent::KINDS.include?(kind) ? kind : nil
    message = thread.messages.create!(account: @account, role: 'assistant', agent_kind: agent_kind, content: reply.content.to_s,
                                      actions: reply.actions, status: reply.status, error_code: reply.error_code&.to_s&.first(60),
                                      conversation_id: conversation&.id)
    thread.update!(last_message_at: message.created_at)
    link_decisions(message, log(agent_kind, thread, reply, conversation, question)) if agent_kind
    message
  end

  def link_decisions(message, activity)
    actions = Array(message.actions).map { |action| action.to_h.deep_stringify_keys }
    return if actions.none? { |action| DECISION_ACTIONS.include?(action['type']) }

    message.update!(actions: actions.map { |action| DECISION_ACTIONS.include?(action['type']) ? action.merge('activity_id' => activity.id) : action })
  end

  def log(kind, thread, reply, conversation, question)
    activity = reply.activity || CrmAiTeamActivity.new
    activity.update!(
      account: @account, agent_kind: kind, kind: reply.activity_kind || 'answer', user: @user, thread_id: thread.id,
      conversation_id: conversation&.id, status: reply.activity_status || activity_status(reply),
      summary: question, payload: reply.payload.to_h.merge(error_code: reply.error_code&.to_s).compact, result: reply.result.to_h
    )
    activity
  end

  def activity_status(reply)
    { 'ok' => 'done', 'blocked' => 'blocked' }.fetch(reply.status, 'failed')
  end
end
