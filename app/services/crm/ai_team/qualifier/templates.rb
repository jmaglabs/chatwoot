# The WhatsApp templates the Qualificador may use for a first contact: approved
# by Meta in a WhatsApp inbox of the account (official API: whatsapp_cloud or
# 360dialog), not for authentication, without a media header and with at most
# one value in the text (filled with the name of the lead). And always with a
# way out: a quick reply button or a line saying how to stop receiving
# ("Não quero receber", "Responda SAIR"...). Without it, nothing is proposed.
# Someone who is not an administrator only gets the templates of the inboxes
# they are a member of (the same reach of the campaigns).
#
#   Crm::AiTeam::Qualifier::Templates.usable(account, account_user)
#   # => [{ 'inbox_id' => 3, 'inbox_name' => 'WhatsApp', 'name' => 'primeiro_contato', 'language' => 'pt_BR',
#   #       'body' => 'Olá {{1}}! ...', 'variable' => '1' }]
module Crm::AiTeam::Qualifier::Templates
  PROVIDERS = %w[whatsapp_cloud default].freeze
  # On the normalized text (Crm::SendStop::KeywordMatcher.normalize). A button only needs the word; the
  # text needs to say how ("Responda SAIR"), so "não pare de sorrir" is no way out.
  EXIT_WORD = /\b(?:sair|parar|pare|cancelar|stop|descadastrar|remover|unsubscribe)\b/
  EXIT_BUTTON = /\A(?:nao quero (?:mais )?receber.*|#{EXIT_WORD.source}.*)\z/
  EXIT_HOW = /\b(?:responda|digite|envie|mande|reply|text|send)\b \w* ?#{EXIT_WORD.source}/
  EXIT_TEXT = /nao quero (?:mais )?receber|descadastr|unsubscribe|opt out|#{EXIT_HOW.source}/

  module_function

  def usable(account, account_user)
    inboxes(account, account_user).where(channel_type: 'Channel::Whatsapp').includes(:channel).flat_map do |inbox|
      channel = inbox.channel
      next [] unless PROVIDERS.include?(channel.provider)

      Array(channel.message_templates).filter_map { |template| entry(inbox, template) }
    end
  end

  # The inboxes the person may send from: all of them for an administrator, else the ones they are a member of.
  def inboxes(account, account_user)
    return account.inboxes.none if account_user.nil?
    return account.inboxes if account_user.administrator?

    account.inboxes.where(id: InboxMember.where(user_id: account_user.user_id).select(:inbox_id))
  end

  # The one asked by name ("Enviar o modelo primeiro_contato"), else the first.
  def pick(templates, text)
    words = text.to_s.downcase
    templates.find { |template| words.include?(template['name'].downcase) } || templates.first
  end

  # The template again at the moment of sending: still approved and still usable.
  def current(account, account_user, inbox_id, name, language)
    usable(account, account_user).find do |template|
      template['inbox_id'] == inbox_id && template['name'] == name && template['language'] == language
    end
  end

  def entry(inbox, template)
    return unless approved?(template)

    components = Array(template['components']).select { |component| component.is_a?(Hash) }
    body = components.find { |component| component['type'] == 'BODY' }
    variables = Whatsapp::TemplateCompleteness.variables(body)
    return unless body && variables.size <= 1 && fits?(components)

    { 'inbox_id' => inbox.id, 'inbox_name' => inbox.name, 'body' => body['text'].to_s, 'variable' => variables.first }
      .merge(identity(template)).compact
  end

  def identity(template)
    { 'name' => template['name'].to_s, 'language' => template['language'].to_s, 'category' => template['category'].to_s.presence }
  end

  def approved?(template)
    template.is_a?(Hash) && template['status'].to_s.casecmp?('approved') && !template['category'].to_s.casecmp?('authentication')
  end

  def fits?(components)
    !header_blocks?(components) && exit?(components)
  end

  # A media header needs a file and a header with a value needs one more value: left out.
  def header_blocks?(components)
    header = components.find { |component| component['type'] == 'HEADER' }
    return false if header.nil?

    header['format'].to_s.upcase != 'TEXT' || Whatsapp::TemplateCompleteness.variables(header).any?
  end

  def exit?(components)
    components.any? do |component|
      buttons = Array(component['buttons']).select { |button| button.is_a?(Hash) && button['type'].to_s.casecmp?('quick_reply') }
      buttons.any? { |button| normalized(button['text']).match?(EXIT_BUTTON) } ||
        (component['type'].in?(%w[BODY FOOTER]) && normalized(component['text']).match?(EXIT_TEXT))
    end
  end

  def normalized(text)
    Crm::SendStop::KeywordMatcher.normalize(text)
  end

  # The text the conversation shows, with the name of the lead in the value.
  def text_for(template, name)
    variable = template['variable']
    return template['body'] if variable.nil?

    template['body'].gsub(/{{\s*#{Regexp.escape(variable)}\s*}}/, name)
  end

  # What WhatsApp gets (the same form as the chatbots and the automation rules).
  def params_for(template, name)
    body = template['variable'] ? { 'body' => { template['variable'] => name } } : {}
    { 'name' => template['name'], 'language' => template['language'], 'category' => template['category'],
      'processed_params' => body, 'content_mode' => 'raw_template' }.compact
  end
end
