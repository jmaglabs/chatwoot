# Uma mensagem no arquivo da pessoa. Campos escolhidos um a um: o que o provedor
# manda a mais (cópia oculta, cabeçalhos, IDs internos) não sai.
class DataExports::Person::MessageRow
  EMAIL_FIELDS = %w[subject from to cc date].freeze
  AD_FIELDS = %w[headline body source_url source_type].freeze

  def initialize(message, contact)
    @message = message
    @contact = contact
    @attrs = message.content_attributes || {}
  end

  # attachments: linhas já resolvidas pelo DataExports::Person::Archive
  def to_h(attachments)
    {
      id: @message.id, created_at: @message.created_at, direction: @message.message_type, author: author, author_name: author_name,
      internal: @message.private, type: @message.content_type, content: @message.content, status: @message.status,
      **edits, template: template, email: email, ad: picked(@attrs['referral'], AD_FIELDS),
      submitted_values: @attrs['submitted_values'] || @attrs['submitted_email'], attachments: attachments.presence
    }.compact
  end

  private

  def author
    return 'system' if @message.activity?

    case @message.sender_type
    when 'Contact' then @message.sender_id == @contact.id ? 'person' : 'other_person'
    when 'User' then 'agent'
    when 'AgentBot', 'Captain::Assistant' then robot
    else @message.incoming? ? 'person' : 'system'
    end
  end

  def robot
    @message.sender_type != 'AgentBot' || @message.sender&.crm_ai_agent? ? 'ai' : 'bot'
  end

  # Outra pessoa na mesma conversa (cópia de e-mail) não é identificada.
  def author_name
    case author
    when 'person' then @contact.name
    when 'agent' then @message.sender&.available_name
    when 'ai', 'bot' then @message.sender&.name
    end
  end

  def edits
    { deleted: cast(@attrs['deleted']), edited: cast(@attrs['is_edited']), previous_content: @attrs['previous_content'].presence }
  end

  def cast(value)
    ActiveModel::Type::Boolean.new.cast(value) || nil
  end

  def template
    params = @message.additional_attributes&.dig('template_params')
    params['name'].presence if params.is_a?(Hash)
  end

  def email
    picked(@attrs['email'], EMAIL_FIELDS)
  end

  def picked(value, fields)
    value.slice(*fields).compact_blank.presence if value.is_a?(Hash)
  end
end
