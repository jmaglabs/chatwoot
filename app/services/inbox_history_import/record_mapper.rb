# rubocop:disable Metrics/ModuleLength, Metrics/AbcSize, Metrics/MethodLength, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
# Turns one conversation of the export format (docs/inbox-history-import.md, keys in Portuguese,
# the same in the JSON file and in the read-only API of the old inbox) into plain Ruby hashes.
# Nothing here touches the database.
module InboxHistoryImport::RecordMapper
  STATUSES = { 'aberta' => :open, 'pendente' => :pending, 'adiada' => :snoozed, 'resolvida' => :resolved, 'fechada' => :resolved }.freeze
  DELIVERY = { 'enviada' => :sent, 'entregue' => :delivered, 'lida' => :read, 'falhou' => :failed }.freeze
  FILE_TYPES = { 'imagem' => :image, 'figurinha' => :image, 'audio' => :audio, 'video' => :video }.freeze
  # Event lines of the old inbox ("Conversa atribuída a ...") become activity messages, as in Chatwoot.
  ACTIVITY_KINDS = %w[evento].freeze
  # PostgreSQL text and jsonb do not take the NUL character: a "\u0000" in any text of the export (message,
  # name, file name) made the whole conversation fail. It carries nothing to read, so it is dropped.
  NUL = "\u0000".freeze

  module_function

  def conversation(raw)
    raw = without_nul(raw.to_h.deep_stringify_keys)
    {
      external_id: required(raw['id'], 'conversa.id'),
      status: STATUSES.fetch(raw['situacao'].to_s.downcase, :resolved),
      original_status: raw['situacao'].to_s.downcase.presence,
      # Resolved conversations only know who resolved them.
      assignee: person(raw['atendente']) || person(raw['resolvida_por']),
      labels: Array(raw['etiquetas']).filter_map { |title| label_title(title) }.uniq,
      created_at: time(raw['criada_em']),
      last_activity_at: time(raw['ultima_atividade_em']),
      resolved_at: time(raw['resolvida_em']),
      contact: contact(raw['contato']),
      referral: hash_or_nil(raw['referral']),
      origin: Array(raw['origem_chatwoot']).filter_map { |item| hash_or_nil(item) }.presence,
      created_at_guessed: raw['criada_em_deduzida'] == true
    }
  end

  def message(raw)
    raw = without_nul(raw.to_h.deep_stringify_keys)
    private_note = ActiveModel::Type::Boolean.new.cast(raw['privada']) || raw['direcao'].to_s == 'nota'
    kind = raw['tipo'].to_s.downcase.presence || 'texto'
    {
      external_id: required(raw['id'], 'mensagem.id'),
      wamid: raw['wamid'].to_s.strip.presence,
      direction: direction(raw['direcao'], kind, private_note),
      private: private_note,
      author: person(raw['autor']),
      author_type: raw.dig('autor', 'tipo').to_s.presence,
      content: raw['texto'].presence&.to_s,
      created_at: required(time(raw['data']), 'mensagem.data'),
      kind: kind,
      delivery: DELIVERY.fetch(raw['entrega'].to_s.downcase, :sent),
      reply_to: reply_to(raw['responde_a']),
      referral: hash_or_nil(raw['referral']),
      template: template(raw['modelo']),
      attachments: Array(raw['anexos']).map { |item| attachment(item) },
      origin: hash_or_nil(raw['origem_chatwoot'])
    }
  end

  def direction(value, kind, private_note)
    return :activity if ACTIVITY_KINDS.include?(kind) && !private_note
    return :incoming if value.to_s == 'entrada' && !private_note

    :outgoing
  end

  # { id:, wamid: } of the quoted message (old format: just the id).
  def reply_to(raw)
    return if raw.blank?
    return { id: raw.to_s, wamid: nil } unless raw.is_a?(Hash)

    raw = raw.deep_stringify_keys
    reply = { id: raw['id'].presence&.to_s, wamid: raw['wamid'].to_s.strip.presence }
    reply.values.any? ? reply : nil
  end

  def attachment(raw)
    raw = raw.to_h.deep_stringify_keys
    {
      external_id: required(raw['id'], 'anexo.id').to_s,
      file_id: raw['arquivo_id'].presence&.to_s,
      filename: raw['nome'].presence&.to_s,
      content_type: raw['mime'].presence&.to_s,
      size: raw['tamanho'].presence&.to_i,
      available: raw['disponivel'] != false,
      reason: raw['motivo'].presence&.to_s,
      url: raw['url'].presence&.to_s
    }
  end

  def file_type(attachment, kind)
    return FILE_TYPES[kind] if FILE_TYPES.key?(kind)

    case attachment[:content_type].to_s
    when %r{\Aimage/} then :image
    when %r{\Aaudio/} then :audio
    when %r{\Avideo/} then :video
    else :file
    end
  end

  def contact(raw)
    raw = raw.to_h.deep_stringify_keys
    { external_id: raw['id'].presence&.to_s, name: raw['nome'].to_s.strip.presence, phone: raw['telefone'].to_s.strip.presence,
      phone_valid: raw['telefone_valido'] != false }
  end

  def person(raw)
    return if raw.blank?

    raw = raw.to_h.deep_stringify_keys
    name = raw['nome'].to_s.strip.presence
    email = raw['email'].to_s.strip.downcase.presence
    return if name.nil? && email.nil?

    { name: name, email: email }
  end

  def template(raw)
    return if raw.blank?

    raw = raw.to_h.deep_stringify_keys
    { name: raw['nome'].to_s, language: raw['idioma'].to_s.presence, params: template_params(raw['parametros']),
      text: raw['texto_final'].presence&.to_s }
  end

  # [{componente: 'body', nome: nil, valor: 'X'}, ...] => { 'body' => { '1' => 'X' } }, the format Chatwoot keeps.
  def template_params(raw)
    return raw unless raw.is_a?(Array) && raw.all?(Hash)

    raw.map(&:stringify_keys).group_by { |item| item['componente'].to_s.downcase.presence || 'body' }.transform_values do |items|
      items.each_with_index.to_h { |item, index| [item['nome'].presence&.to_s || (index + 1).to_s, item['valor']] }
    end
  end

  # Labels in Chatwoot are lower case letters, digits, "-" and "_".
  def label_title(title)
    title.to_s.strip.downcase.gsub(/\s+/, '-').gsub(/[^\p{L}\p{N}_-]/, '').presence
  end

  def time(value)
    return if value.blank?

    Time.zone.parse(value.to_s) || raise(ArgumentError, "data inválida: #{value.to_s.truncate(40)}")
  end

  def without_nul(value)
    case value
    when String then value.include?(NUL) ? value.delete(NUL) : value
    when Hash then value.transform_values { |item| without_nul(item) }
    when Array then value.map { |item| without_nul(item) }
    else value
    end
  end

  def hash_or_nil(value)
    value.is_a?(Hash) && value.present? ? value.deep_stringify_keys : nil
  end

  def required(value, field)
    raise ArgumentError, "campo obrigatório vazio: #{field}" if value.blank?

    value.is_a?(Integer) ? value.to_s : value
  end
end
# rubocop:enable Metrics/ModuleLength, Metrics/AbcSize, Metrics/MethodLength, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
