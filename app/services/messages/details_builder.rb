# "Ver detalhes da mensagem": junta o que o Chatwoot sabe de uma mensagem
# (situação, ids, canal, autor, datas e o anúncio de origem) para o modal do
# painel.
#
# Só usa dados que já existem. Marco que a mensagem já passou mas cujo horário
# não foi guardado volta com `at: nil` (o painel mostra "não registrado"); marco
# que ainda não aconteceu não entra na lista.
class Messages::DetailsBuilder
  # Canais sem plataforma de envio externa: a mensagem fica pronta ao ser criada.
  INTERNAL_CHANNELS = %w[Channel::WebWidget Channel::Api].freeze
  # Marcos de entrega que cada situação já passou.
  STATUS_STEPS = { 'delivered' => %w[delivered], 'read' => %w[delivered read], 'failed' => %w[failed] }.freeze

  def initialize(message)
    @message = message
  end

  def perform
    {
      id: message.id,
      conversation_id: message.conversation.display_id,
      source_id: message.source_id.presence,
      message_type: message.message_type,
      private: message.private?,
      status: status,
      external_error: (message.external_error.presence if status == 'failed'),
      channel: channel,
      author: author,
      timeline: timeline,
      edited: edited?,
      deleted: deleted?,
      read_by: read_by,
      ad: ad
    }
  end

  private

  attr_reader :message

  def attrs
    @attrs ||= (message.content_attributes || {}).stringify_keys
  end

  def ad
    Messages::AdDetails.new(message).perform
  end

  def outgoing?
    message.outgoing? || message.template?
  end

  def external_channel?
    INTERNAL_CHANNELS.exclude?(message.inbox.channel_type)
  end

  def status
    return 'note' if message.private?
    return 'received' if message.incoming?
    return message.status if %w[failed read delivered].include?(message.status)
    return 'sending' if external_channel? && message.source_id.blank?

    'sent'
  end

  def channel
    inbox = message.inbox
    { type: inbox.channel_type, provider: inbox.channel.try(:provider), inbox_id: inbox.id, inbox_name: inbox.name }
  end

  def edited?
    ActiveModel::Type::Boolean.new.cast(attrs['is_edited']) || false
  end

  def deleted?
    ActiveModel::Type::Boolean.new.cast(attrs['deleted']) || false
  end

  # Marcos na ordem em que acontecem. O horário vem de message_status_events;
  # mensagens anteriores a essa tabela ficam com `at: nil`.
  def timeline
    first = { key: outgoing? ? 'created' : 'received', at: message.created_at.to_i }
    [first] + reached_steps.map { |key| { key: key, at: recorded_times[key]&.to_i } }
  end

  # Primeira vez de cada marco; para "falhou", a última tentativa.
  def recorded_times
    @recorded_times ||= message.status_events.reorder(:occurred_at).each_with_object({}) do |event, times|
      times[event.event] = event.occurred_at if event.event == 'failed' || !times.key?(event.event)
    end
  end

  def reached_steps
    [*delivery_steps, ('edited' if edited?), ('deleted' if deleted?)].compact
  end

  def delivery_steps
    return [] if message.private? || !outgoing?

    steps = []
    steps << 'sent_to_platform' if external_channel? && message.source_id.present?
    steps.concat(STATUS_STEPS.fetch(message.status, []))
  end

  def author
    base_author.merge(via: via)
  end

  # Agentes da conta que abriram a conversa depois que a mensagem chegou: a
  # primeira vez de cada um. Quem escreveu a mensagem não entra.
  def read_by
    first_reads = first_read_by_user
    return [] if first_reads.empty?

    readers = message.account.users.where(id: first_reads.keys).map do |user|
      { id: user.id, name: user.available_name.presence || user.name, at: first_reads[user.id].to_i }
    end
    readers.sort_by { |reader| [reader[:at], reader[:name].to_s] }
  end

  def first_read_by_user
    reads = ConversationRead.where(account_id: message.account_id, conversation_id: message.conversation_id)
                            .where(read_at: message.created_at..)
    reads = reads.where.not(user_id: message.sender_id) if message.sender_type == 'User'
    reads.group(:user_id).minimum(:read_at)
  end

  # Como a mensagem saiu quando não foi digitada na conversa: follow-up, campanha etc.
  def via
    outbound_id = attrs['crm_outbound_id']
    return CrmOutboundMessage.where(account_id: message.account_id, id: outbound_id).pick(:source_type) if outbound_id.present?
    return 'campaign' if (message.additional_attributes || {})['campaign_id'].present?

    nil
  end

  def base_author
    return { kind: 'native_app', name: message.inbox.name } if ActiveModel::Type::Boolean.new.cast(attrs['external_echo'])

    return automation_author if attrs['automation_rule_id'].present?

    sender_author(message.sender)
  end

  def sender_author(sender)
    case sender
    when User then { kind: 'agent', name: sender.available_name.presence || sender.name, id: sender.id }
    when Contact then { kind: 'contact', name: sender.name.presence, id: sender.id }
    when AgentBot then bot_author(sender)
    when nil then system_author
    else { kind: 'ai', name: sender.try(:name) }
    end
  end

  def bot_author(bot)
    ai_agent = CrmAiAgent.find_by(account_id: message.account_id, agent_bot_id: bot.id) if defined?(CrmAiAgent)
    return { kind: 'ai', name: ai_agent.name } if ai_agent

    { kind: 'bot', name: bot.name }
  end

  def automation_author
    { kind: 'automation', name: message.account.automation_rules.where(id: attrs['automation_rule_id']).pick(:name) }
  end

  def system_author
    campaign_id = (message.additional_attributes || {})['campaign_id']
    return { kind: 'campaign', name: message.account.campaigns.find_by(id: campaign_id)&.title } if campaign_id.present?

    { kind: 'system', name: nil }
  end
end
