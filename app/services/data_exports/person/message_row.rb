# Uma mensagem no arquivo da pessoa. Campos escolhidos um a um: o que o provedor
# manda a mais (cópia oculta, cabeçalhos, IDs internos) não sai.
class DataExports::Person::MessageRow
  EMAIL_FIELDS = %w[subject from to cc date].freeze
  EMAIL_ADDRESSES = %w[from to cc].freeze
  AD_FIELDS = %w[headline body source_url source_type].freeze

  # emails: DataExports::Person::EmailIdentity do contato
  def initialize(message, contact, emails)
    @message = message
    @contact = contact
    @emails = emails
    @attrs = message.content_attributes || {}
  end

  # attachments: linhas já resolvidas pelo DataExports::Person::Archive
  def to_h(attachments)
    {
      id: @message.id, created_at: @message.created_at, direction: @message.message_type, author: author, author_name: author_name,
      internal: @message.private, type: @message.content_type, content: @message.content, status: @message.status,
      **edits, template: template, email: email, ad: picked(@attrs['referral'], AD_FIELDS),
      submitted_values: @attrs['submitted_values'] || @attrs['submitted_email'], attachments: attachments.presence,
      reactions: reactions.presence
    }.compact
  end

  def author
    @author ||= @message.activity? ? 'system' : email_author || sender_author
  end

  private

  # E-mail recebido: decide pelo endereço de quem enviou.
  def email_author
    return unless @message.incoming?

    wrote = @emails.wrote?(@attrs['email'])
    return if wrote.nil?

    wrote ? 'person' : 'other_person'
  end

  def sender_author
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

  # A reação da pessoa e a da empresa, quando há.
  def reactions
    @message.reactions.select(&:emoji).map do |reaction|
      { author: reaction.customer? ? 'person' : 'company', emoji: reaction.emoji, reacted_at: reaction.reacted_at }
    end
  end

  def cast(value)
    ActiveModel::Type::Boolean.new.cast(value) || nil
  end

  def template
    params = @message.additional_attributes&.dig('template_params')
    params['name'].presence if params.is_a?(Hash)
  end

  def email
    fields = picked(@attrs['email'], EMAIL_FIELDS)
    fields&.to_h { |name, value| [name, EMAIL_ADDRESSES.include?(name) ? @emails.visible(value, @message.inbox) : value] }
  end

  def picked(value, fields)
    value.slice(*fields).compact_blank.presence if value.is_a?(Hash)
  end
end
