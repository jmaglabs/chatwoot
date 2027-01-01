# "@IA" in a private note of a conversation: the person asks the AI about the
# conversation ("@IA resume e sugere o próximo passo") and the answer comes back
# as another private note. Only the team sees it; nothing goes to the customer.
#
# Help for the team, like the reply suggestion: it also works for a contact
# with the AI blocked, and never pauses the AI agent of the conversation.
class Crm::AiTeam::ConversationNote
  TRIGGER = /\A\s*@ia\b[\s:,.-]*/i
  SOURCE_PREFIX = 'crm-ai-team-'.freeze
  TRANSCRIPT_MESSAGES = 40
  MESSAGE_CHARS = 600
  MAX_TOKENS = 700
  # The "!" that turns a Markdown link into an image: a message loads images as soon as it is read.
  MARKDOWN_IMAGE = /!+(?=\[)/

  SYSTEM = <<~PROMPT.freeze
    You are the internal assistant of a customer service and sales team, inside one conversation with a customer.
    A person of the team asked you something about this conversation. Your answer is a private note: only the
    team reads it, the customer never does.
    Rules:
    - Answer in %<language>s, short and practical: at most 8 lines, Markdown bullets allowed.
    - Base everything on the transcript. Never invent facts, prices, dates or promises. If something is unknown,
      say what is missing.
    - When asked for a summary, give: what the customer wants, what was already done or promised, and the
      open points. When asked for a next step, suggest one concrete action and, if useful, a reply text the
      person can send.
    - You cannot send messages or change anything: never say that you did.
  PROMPT

  def self.trigger?(message)
    message.private? && message.outgoing? && message.sender_type == 'User' && TRIGGER.match?(message.content.to_s)
  end

  def initialize(message)
    @message = message
    @conversation = message.conversation
    @account = message.account
    @user = message.sender
  end

  def perform
    return unless AccountModules.enabled?(@account, 'ai_agents')

    question = @message.content.to_s.sub(TRIGGER, '').strip
    Crm::AiTeam.in_account_language(@account) do
      question = I18n.t('crm_ai_team.note.default_question') if question.blank?
      reply = answer(question)
      note = post(reply)
      log(question, reply, note)
      note
    end
  end

  private

  def answer(question)
    client = Crm::AiTeam.client(@account, source: @message, conversation: @conversation)
    reason = Crm::AiTeam.provider_for(@account) ? client.blocked_reason : :provider_missing
    return Crm::AiTeam::Reply.new(content: I18n.t("crm_ai_team.note.blocked.#{blocked_key(reason)}"), status: 'blocked', error_code: reason) if reason

    result = client.chat(prompt: "#{transcript}\n\nQUESTION OF THE TEAM: #{question}", system: system_prompt, temperature: 0.3,
                         max_tokens: MAX_TOKENS)
    return Crm::AiTeam::Reply.new(content: result.content.to_s.strip) if result.ok?

    reason = result.blocked_reason || result.error_code
    Crm::AiTeam::Reply.new(content: I18n.t("crm_ai_team.note.blocked.#{blocked_key(reason)}"), status: 'error', error_code: reason)
  end

  def system_prompt
    format(SYSTEM, language: @account.locale.to_s.start_with?('pt') ? 'Brazilian Portuguese' : 'the language of the question')
  end

  # The last messages: the customer's and the public answers, plus the notes of
  # the team (not the earlier answers of this assistant).
  def transcript
    messages = @conversation.messages.where(message_type: %i[incoming outgoing]).where.not(id: @message.id)
                            .where('messages.source_id IS NULL OR messages.source_id NOT LIKE ?', "#{SOURCE_PREFIX}%")
                            .reorder(id: :desc).limit(TRANSCRIPT_MESSAGES).to_a.reverse
    lines = messages.map { |message| "#{speaker(message)}: #{message.content.to_s.squish.truncate(MESSAGE_CHARS)}" }
    "TRANSCRIPT (oldest first):\n#{lines.join("\n").presence || '(empty)'}"
  end

  def speaker(message)
    return 'CUSTOMER' if message.incoming?
    return 'TEAM NOTE' if message.private?

    message.sender_type == 'User' ? 'TEAM' : 'BOT/AI'
  end

  def post(reply)
    header = I18n.t('crm_ai_team.note.header', name: @user.try(:available_name) || @user.try(:name))
    @conversation.messages.create!(
      account_id: @account.id, inbox_id: @conversation.inbox_id, message_type: :outgoing, private: true,
      content: "#{header}\n\n#{without_images(reply.content)}", source_id: "#{SOURCE_PREFIX}#{@message.id}"
    )
  end

  # An address written by the AI (it reads what the customer sends) is only opened by a click.
  def without_images(text)
    text.to_s.gsub(MARKDOWN_IMAGE, '')
  end

  def log(question, reply, note)
    CrmAiTeamActivity.create!(
      account: @account, agent_kind: CrmAiTeamActivity::ASSISTANT, kind: 'note', user: @user, conversation_id: @conversation.id,
      status: { 'ok' => 'done', 'blocked' => 'blocked' }.fetch(reply.status, 'failed'), summary: question,
      payload: { note_id: note.id, error_code: reply.error_code&.to_s }.compact
    )
  end

  def blocked_key(reason)
    %w[disabled provider_missing over_budget].include?(reason.to_s) ? reason.to_s : 'failed'
  end
end
