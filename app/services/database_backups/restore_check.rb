# Monthly check that the newest off-site copy can be restored, without touching any database:
# downloads it from the bucket to a private temporary folder, reads it whole with pg_restore
# and compares its number of tables with the live database. The file is removed at the end.
require 'aws-sdk-s3'

class DatabaseBackups::RestoreCheck
  class Error < StandardError; end

  # The newest copy must be at most this old, or the daily copy is not running.
  MAX_AGE = 2.days
  # A release between the copy and the check can add a few tables.
  TABLE_TOLERANCE = 5

  Result = Struct.new(:key, :bytes, :tables, :live_tables, keyword_init: true)

  def initialize(settings: DatabaseBackups::Settings.new, client: nil, now: Time.current)
    @settings = settings
    @client = client
    @now = now.utc
  end

  def perform
    raise Error, 'Cópia externa sem bucket ou chave configurados.' unless settings.configured?

    object = newest_copy
    raise Error, 'Nenhuma cópia encontrada no bucket.' unless object

    check_age!(object.key)
    Dir.mktmpdir('chatwoot-db-restore-check') { |dir| check_copy(object, File.join(dir, 'copia.dump')) }
  end

  private

  attr_reader :settings, :now

  def client
    @client ||= settings.s3_client
  end

  def check_age!(key)
    stamp = DatabaseBackups::OffsiteBackup.stamp_of(key, settings.prefix)
    raise Error, "A cópia mais nova é de #{stamp.iso8601}: a cópia diária parou." if stamp < now - MAX_AGE
  end

  def check_copy(object, path)
    client.get_object(bucket: settings.bucket, key: object.key, response_target: path)
    File.chmod(0o600, path)
    size = File.size(path)
    raise Error, "Baixei #{size} bytes, o bucket informa #{object.size}." unless size == object.size

    tables = DatabaseBackups::PgTools.verify(path)
    live_tables = ActiveRecord::Base.connection.tables.size
    raise Error, "A cópia tem #{tables} tabelas, o banco tem #{live_tables}." if tables < live_tables - TABLE_TOLERANCE

    Result.new(key: object.key, bytes: size, tables: tables, live_tables: live_tables)
  end

  def newest_copy
    newest = nil
    client.list_objects_v2(bucket: settings.bucket, prefix: "#{settings.prefix}/").each do |page|
      page.contents.each do |object|
        stamp = DatabaseBackups::OffsiteBackup.stamp_of(object.key, settings.prefix)
        next unless stamp

        newest = [stamp, object] if newest.nil? || stamp > newest.first
      end
    end
    newest&.last
  end
end
