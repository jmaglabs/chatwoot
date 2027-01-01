# Executa as ferramentas MCP em nome de um robô (AgentBot da conta).
#
# Escopo: só as caixas em que o robô está conectado (AgentBotInbox ativo), só
# conversas dessas caixas e só contatos que têm conversa nelas. Resposta ao
# cliente só com a conversa pendente (o robô no comando); depois da passagem
# para uma pessoa, o robô só deixa nota privada.
class Mcp::Tools
  class Error < StandardError; end

  PAGE_SIZE = 25
  STATUSES = %w[pending open snoozed resolved].freeze
  CONTACT_FIELDS = %w[name email phone_number].freeze

  # Número da conversa usada na última chamada (para o log de auditoria).
  attr_reader :conversation_id

  def initialize(bot)
    @bot = bot
    @account = bot.account
  end

  def call(name, arguments)
    raise ArgumentError, "Unknown tool: #{name}" unless Mcp::ToolDefinitions::NAMES.include?(name)

    @args = (arguments.is_a?(Hash) ? arguments : {}).with_indifferent_access
    send(:"tool_#{name}")
  end

  def inboxes
    @inboxes ||= @account.inboxes.where(id: AgentBotInbox.active.where(agent_bot_id: @bot.id).select(:inbox_id))
  end

  private

  def tool_list_inboxes
    { inboxes: inboxes.order(:id).map { |inbox| Mcp::Presenter.inbox(inbox) } }
  end

  def tool_list_conversations
    page = [@args[:page].to_i, 1].max
    records = filtered_conversations.offset((page - 1) * PAGE_SIZE).limit(PAGE_SIZE + 1).to_a
    { conversations: records.first(PAGE_SIZE).map { |record| Mcp::Presenter.conversation(record) },
      page: page, has_more: records.size > PAGE_SIZE }
  end

  def filtered_conversations
    scope = conversations.includes(:contact, :assignee, :team).order(last_activity_at: :desc, id: :desc)
    scope = scope.where(inbox_id: find_inbox(@args[:inbox_id]).id) if @args[:inbox_id].present?
    status = @args[:status].presence || 'pending'
    raise Error, "Invalid status: #{status}" unless status == 'all' || STATUSES.include?(status)

    status == 'all' ? scope : scope.where(status: status)
  end

  def tool_get_conversation
    conversation = find_conversation
    limit = @args[:limit].to_i.clamp(1, 50)
    limit = 20 if @args[:limit].blank?
    scope = visible_messages(conversation).includes(:sender, :attachments).reorder(id: :desc)
    scope = scope.where(id: ...@args[:before_message_id].to_i) if @args[:before_message_id].present?
    records = scope.limit(limit + 1).to_a
    { conversation: Mcp::Presenter.conversation(conversation),
      messages: records.first(limit).reverse.map { |record| Mcp::Presenter.message(record) },
      has_older: records.size > limit }
  end

  # Notas privadas só quando a conta deixa robôs externos lerem (Configurações > Robôs).
  def visible_messages(conversation)
    scope = conversation.messages
    @account.bots_can_read_private_notes? ? scope : scope.where(private: false)
  end

  def tool_send_message
    conversation = find_conversation
    raise Error, 'The conversation is with a human (not pending); add a private note instead.' unless with_bot?(conversation)

    message = create_message(conversation, private: false)
    { message_id: message.id, conversation_id: conversation.display_id }
  end

  def tool_add_private_note
    conversation = find_conversation
    message = create_message(conversation, private: true)
    { message_id: message.id, conversation_id: conversation.display_id }
  end

  def tool_update_labels
    conversation = find_conversation
    to_add = label_titles(:add)
    known = @account.labels.for_conversations.where(title: to_add).pluck(:title)
    unknown = to_add - known
    raise Error, "Unknown labels: #{unknown.join(', ')}" if unknown.any?

    conversation.update_labels((conversation.label_list - label_titles(:remove) + known).uniq)
    { conversation_id: conversation.display_id, labels: conversation.reload.label_list }
  end

  def label_titles(key)
    Array(@args[key]).map { |title| title.to_s.strip.downcase }.compact_blank
  end

  def tool_list_handoff_targets
    inbox = find_inbox(@args[:inbox_id])
    { teams: @account.teams.order(:name).map { |team| { id: team.id, name: team.name } },
      agents: inbox.assignable_agents.map { |agent| { id: agent.id, name: agent.available_name } } }
  end

  def tool_handoff_to_human
    conversation = find_conversation
    raise Error, 'The conversation is already with a human (not pending); add a private note instead.' unless with_bot?(conversation)

    team = find_team
    assignee = find_assignee(conversation)
    create_message(conversation, private: true, content: @args[:note]) if @args[:note].present?
    conversation.bot_handoff!
    conversation.update!(team: team) if team
    Conversations::AssignmentService.new(conversation: conversation, assignee_id: assignee.id).perform if assignee
    { conversation: Mcp::Presenter.conversation(conversation.reload) }
  end

  def tool_get_contact
    { contact: Mcp::Presenter.contact(find_contact) }
  end

  def tool_update_contact
    contact = find_contact
    attributes = @args.slice(*CONTACT_FIELDS).transform_values { |value| value.to_s.strip.presence }
    custom = @args[:custom_attributes]
    raise Error, 'custom_attributes must be an object' if custom.present? && !custom.is_a?(Hash)

    attributes[:custom_attributes] = (contact.custom_attributes || {}).merge(custom.to_h) if custom.present?
    raise Error, contact.errors.full_messages.to_sentence unless contact.update(attributes)

    { contact: Mcp::Presenter.contact(contact) }
  end

  def with_bot?(conversation)
    conversation.pending? && !Conversations::PendingRule.passed_to_team?(conversation)
  end

  def conversations
    @account.conversations.where(inbox_id: inboxes.select(:id))
  end

  def find_inbox(id)
    inboxes.find_by(id: id) || raise(Error, "Inbox #{id} is not connected to this bot")
  end

  def find_conversation
    id = @args[:conversation_id].to_i
    conversation = conversations.find_by(display_id: id)
    raise Error, "Conversation #{id} not found in the inboxes of this bot" unless conversation

    @conversation_id = conversation.display_id
    conversation
  end

  def find_contact
    id = @args[:contact_id].to_i
    contact = @account.contacts.where(id: conversations.select(:contact_id)).find_by(id: id)
    contact || raise(Error, "Contact #{id} not found in the inboxes of this bot")
  end

  def find_team
    return if @args[:team_id].blank?

    @account.teams.find_by(id: @args[:team_id]) || raise(Error, "Team #{@args[:team_id]} not found")
  end

  def find_assignee(conversation)
    return if @args[:assignee_id].blank?

    agent = conversation.inbox.assignable_agents.find { |user| user.id == @args[:assignee_id].to_i }
    agent || raise(Error, "Agent #{@args[:assignee_id]} cannot receive conversations of this inbox")
  end

  def create_message(conversation, private:, content: @args[:content])
    raise Error, 'content is required' if content.blank?
    raise Error, 'content is too long (max 10000 characters)' if content.to_s.length > 10_000

    # An AI wrote it: the builder takes that only from a plain hash.
    params = { content: content.to_s, message_type: 'outgoing', private: private, machine_written: true }
    Messages::MessageBuilder.new(@bot, conversation, params).perform
  end
end
