# Gera o ZIP com os dados de uma pessoa (LGPD). Só roda enquanto quem pediu ainda
# é administrador da conta: a permissão é conferida no começo, a cada lote e antes
# de publicar o arquivo.
class DataExports::PersonJob < ApplicationJob
  class Superseded < StandardError; end

  queue_as :low

  def perform(data_export, run_id)
    @export = data_export
    @run_id = run_id
    I18n.with_locale(account_locale) { generate if claim }
  rescue Superseded
    nil
  rescue StandardError => e
    I18n.with_locale(account_locale) { fail_export(e) }
    raise unless e.is_a?(ActiveRecord::RecordNotFound)
  end

  private

  # `locale` já existe no ActiveJob.
  def account_locale
    @export.account.locale.presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale
  end

  def generate
    archive = DataExports::Person::Archive.new(@export)
    update_run!(total_records: archive.total)
    Dir.mktmpdir('person-export') do |dir|
      path = File.join(dir, 'export.zip')
      archive.write(path) { |done| update_run!(processed_records: done) }
      File.open(path, 'rb') { |file| DataExports::Publication.new(@export, @run_id).publish!(file, filename, 'application/zip') }
    end
  end

  # Sem nome, telefone nem e-mail: só o ID do contato.
  def filename
    "#{I18n.t('person_exports.files.archive')}-#{@export.export_options['contact_id']}-#{@export.id}.zip"
  end

  def claim
    @export.with_lock do
      next false unless @export.pending? && @export.active_run_id == @run_id

      @export.requester_authorized? ? @export.update!(status: :processing, started_at: Time.current) : finish_failed('access_revoked')
    end
  end

  # updated_at mostra que o trabalho continua, mesmo numa conversa longa.
  def update_run!(**attributes)
    @export.with_lock do
      raise Superseded unless @export.owns_run?(@run_id)
      raise Pundit::NotAuthorizedError unless @export.requester_authorized?

      @export.update!(**attributes, updated_at: Time.current)
    end
  end

  def fail_export(error)
    reason = case error
             when Pundit::NotAuthorizedError then 'access_revoked'
             when ActiveRecord::RecordNotFound then 'contact_missing'
             else 'failed'
             end
    @export.with_lock { finish_failed(reason) if @export.owns_run?(@run_id) }
  end

  def finish_failed(reason)
    @export.update!(status: :failed, completed_at: Time.current, error_message: I18n.t("person_exports.errors.#{reason}"))
    false
  end
end
