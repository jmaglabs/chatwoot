# Recovers files the export no longer has from an older Chatwoot install of the same inbox.
#
# A message of the export can say where it came from (origem_chatwoot: caixa, conversa, mensagem). When
# its file is not in the export, the old database (read only) says which file the old message had, and
# the file is downloaded from the old bucket. The importer then stores a copy in the current storage
# (our S3): no imported attachment points to the old bucket.
#
# Configuration (all from the environment, nothing is logged):
#   LEGACY_CHATWOOT_DATABASE   database name of the old install, on the same Postgres server
#   LEGACY_CHATWOOT_INBOX_IDS  old inbox ids allowed for this run, e.g. "48"
#   LEGACY_STORAGE_BUCKET, LEGACY_STORAGE_ENDPOINT, LEGACY_STORAGE_REGION,
#   LEGACY_STORAGE_ACCESS_KEY_ID, LEGACY_STORAGE_SECRET_ACCESS_KEY  (a read-only key is enough)
class InboxHistoryImport::LegacyChatwoot
  LegacyFile = Struct.new(:attachment_id, :blob_id, :key, :filename, :content_type, :byte_size, :checksum, :service_name, keyword_init: true)
  # A file the old install kept on its own disk (service "local") is not in the bucket.
  DISK_SERVICES = %w[local].freeze
  FILES_SQL = <<~SQL.squish.freeze
    SELECT a.id AS attachment_id, b.id AS blob_id, b.key, b.filename, b.content_type, b.byte_size, b.checksum, b.service_name
    FROM attachments a
    JOIN messages m ON m.id = a.message_id
    JOIN active_storage_attachments asa ON asa.record_type = 'Attachment' AND asa.record_id = a.id AND asa.name = 'file'
    JOIN active_storage_blobs b ON b.id = asa.blob_id
    WHERE a.message_id = $1 AND m.inbox_id = $2
    ORDER BY a.id
  SQL
  ENV_KEYS = %w[LEGACY_STORAGE_BUCKET LEGACY_STORAGE_ENDPOINT LEGACY_STORAGE_ACCESS_KEY_ID LEGACY_STORAGE_SECRET_ACCESS_KEY].freeze

  class IntegrityError < StandardError; end

  # nil when LEGACY_CHATWOOT_DATABASE is not set: the import then works as before.
  def self.from_env(env = ENV)
    return if env['LEGACY_CHATWOOT_DATABASE'].blank?

    missing = (ENV_KEYS + ['LEGACY_CHATWOOT_INBOX_IDS']).select { |key| env[key].blank? }
    raise ArgumentError, "faltam variáveis do Chatwoot antigo: #{missing.join(', ')}" if missing.any?

    new(
      database: env['LEGACY_CHATWOOT_DATABASE'],
      inbox_ids: env['LEGACY_CHATWOOT_INBOX_IDS'].split(',').map { |id| Integer(id.strip) },
      s3_client: Aws::S3::Client.new(
        access_key_id: env['LEGACY_STORAGE_ACCESS_KEY_ID'], secret_access_key: env['LEGACY_STORAGE_SECRET_ACCESS_KEY'],
        endpoint: env['LEGACY_STORAGE_ENDPOINT'], region: env['LEGACY_STORAGE_REGION'].presence || 'us-east-1', force_path_style: true
      ),
      bucket: env['LEGACY_STORAGE_BUCKET']
    )
  end

  # connection: an open PG connection (tests); without it, a read-only connection to `database` on the
  # server of the current database.
  def initialize(inbox_ids:, s3_client:, bucket:, database: nil, connection: nil)
    raise ArgumentError, 'informe as caixas do Chatwoot antigo' if inbox_ids.blank?

    @database = database
    @connection = connection
    @inbox_ids = inbox_ids.to_set(&:to_i)
    @s3 = s3_client
    @bucket = bucket
    @cache = {}
  end

  # The files of the old message named by origem_chatwoot, in the old order. Empty when the origin has no
  # message id or its inbox is not one of the allowed ones.
  def files_for(origin)
    origin = origin.to_h.stringify_keys
    inbox_id = origin['caixa'].to_i
    message_id = origin['mensagem'].to_i
    return [] unless message_id.positive? && @inbox_ids.include?(inbox_id)

    @cache[[inbox_id, message_id]] ||= connection.exec_params(FILES_SQL, [message_id, inbox_id]).map do |row|
      LegacyFile.new(attachment_id: row['attachment_id'].to_i, blob_id: row['blob_id'].to_i, key: row['key'], filename: row['filename'],
                     content_type: row['content_type'], byte_size: row['byte_size'].to_i, checksum: row['checksum'],
                     service_name: row['service_name'])
    end
  end

  # Yields the downloaded file, checked against the checksum the old install saved.
  def open(file)
    raise InboxHistoryImport::AttachmentUnavailable if DISK_SERVICES.include?(file.service_name.to_s)

    Tempfile.create(['legacy', File.extname(file.filename.to_s)], binmode: true) do |tempfile|
      @s3.get_object(bucket: @bucket, key: file.key, response_target: tempfile.path)
      verify!(file, tempfile.path)
      yield tempfile, file.content_type, file.filename
    end
  rescue Aws::S3::Errors::NoSuchKey, Aws::S3::Errors::NotFound
    raise InboxHistoryImport::AttachmentUnavailable
  end

  def close
    @own_connection&.close
  end

  private

  def verify!(file, path)
    return if file.checksum.blank? || Digest::MD5.file(path).base64digest == file.checksum

    raise IntegrityError, "checksum do blob #{file.blob_id}"
  end

  def connection
    @connection ||= @own_connection = open_connection
  end

  def open_connection
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    conn = PG.connect(host: config[:host], port: config[:port], user: config[:username], password: config[:password], dbname: @database)
    # Read only: nothing in the old install can change.
    conn.exec('SET SESSION CHARACTERISTICS AS TRANSACTION READ ONLY')
    conn
  end
end
