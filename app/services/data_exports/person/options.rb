# Pedido de exportação dos dados de uma pessoa: guarda só o ID do contato, nunca
# o nome, o telefone ou o e-mail.
class DataExports::Person::Options
  KEYS = %w[contact_id include_internal time_zone].freeze

  def initialize(account:, options:)
    @account = account
    @options = options.except('data_type')
  end

  def stored_options
    unknown = @options.keys - KEYS
    raise DataExports::InvalidOptions, "Unsupported options: #{unknown.join(', ')}." if unknown.any?

    { 'contact_id' => contact_id, 'include_internal' => include_internal, 'time_zone' => time_zone }
  end

  private

  def contact_id
    id = Integer(@options['contact_id'].to_s, 10, exception: false)
    raise DataExports::InvalidOptions, 'contact_id must be a contact of this account.' unless id && @account.contacts.exists?(id: id)

    id
  end

  # Ligado por padrão: o que a equipe anotou sobre a pessoa também é dado dela.
  def include_internal
    ActiveModel::Type::Boolean.new.cast(@options.fetch('include_internal', true)) == true
  end

  def time_zone
    ActiveSupport::TimeZone[@options['time_zone'].to_s] ? @options['time_zone'].to_s : 'UTC'
  end
end
