class DataExports::Admission
  LIMIT = 2

  class CapacityExceeded < StandardError; end
  class RetryUnavailable < StandardError; end

  def initialize(account)
    @account = account
  end

  def create!(requester:, type:, options:, replacing: nil)
    @account.with_lock do
      replace_stalled!(replacing) if replacing
      check_capacity!
      @account.data_exports.create!(initiated_by: requester, data_type: type, name: export_name(type, options),
                                    export_options: options, active_run_id: SecureRandom.uuid)
    end
  end

  def retry!(entry)
    @account.with_lock do
      export = @account.data_exports.lock.find(entry.id)
      raise RetryUnavailable unless export.retryable?
      raise Pundit::NotAuthorizedError unless export.requester_authorized?

      check_capacity!(export)
      export.update!(status: :pending, active_run_id: SecureRandom.uuid, started_at: nil, completed_at: nil, processed_records: 0,
                     total_records: nil, error_message: nil, notification_sent_at: nil)
      export
    end
  end

  def capacity
    { limit: LIMIT, in_use: @account.data_exports.active.count }
  end

  private

  # Sem o nome da pessoa: a lista de exportações e o e-mail mostram este texto.
  def export_name(type, options)
    date = Date.current
    return "#{type.capitalize} - #{date.iso8601}" unless type == 'person'

    I18n.with_locale(@account.locale.presence || I18n.default_locale) do
      I18n.t('person_exports.name', contact_id: options['contact_id'], date: date.strftime(I18n.t('person_exports.date_format')))
    end
  end

  def replace_stalled!(previous)
    entry = @account.data_exports.lock.find(previous.id)
    return unless entry.pending? || entry.processing?

    raise DataExports::InvalidOptions, 'This export is still running.' unless entry.stalled?

    entry.update!(status: :failed, completed_at: Time.current, active_run_id: nil,
                  error_message: 'The stalled export was replaced by a new export.')
  end

  def check_capacity!(entry = nil)
    active = @account.data_exports.active
    active = active.where.not(id: entry.id) if entry
    raise CapacityExceeded if active.limit(LIMIT).count >= LIMIT
  end
end
