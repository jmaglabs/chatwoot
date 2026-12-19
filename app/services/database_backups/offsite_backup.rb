# Daily copy of the database outside the server (JMAG Labs).
#
# 1. pg_dump in custom format to a private temporary folder;
# 2. checks the copy with pg_restore (table of contents and every entry);
# 3. sends it to the bucket at <prefix>/AAAA/MM/DD/chatwoot-db-<UTC>-<sha>.dump, with its MD5,
#    and confirms the size the bucket kept;
# 4. only then deletes copies older than the retention (30 days), and only files of this
#    folder with this exact name format. The 7 newest copies always stay.
require 'aws-sdk-s3'
require 'digest'

class DatabaseBackups::OffsiteBackup
  class Error < StandardError; end

  FILE_NAME = %r{\A(?<y>\d{4})/(?<m>\d{2})/(?<d>\d{2})/chatwoot-db-
                 (?<stamp>(?<sy>\d{4})(?<sm>\d{2})(?<sd>\d{2})T(?<h>\d{2})(?<mi>\d{2})(?<s>\d{2})Z)
                 (?:-[0-9a-f]{1,40})?\.dump\z}x
  MIN_KEEP = 7
  UPLOAD_ATTEMPTS = 3

  Result = Struct.new(:key, :bytes, :tables, :pruned, :prune_error, keyword_init: true)

  def self.stamp_of(key, prefix)
    relative = key.to_s.delete_prefix("#{prefix}/")
    return if relative == key.to_s

    match = FILE_NAME.match(relative)
    return unless match
    return unless [match[:y], match[:m], match[:d]] == [match[:sy], match[:sm], match[:sd]]

    Time.utc(*match.values_at(:sy, :sm, :sd, :h, :mi, :s).map(&:to_i))
  rescue ArgumentError
    nil
  end

  def initialize(settings: DatabaseBackups::Settings.new, client: nil, now: Time.current, retry_wait: 2)
    @settings = settings
    @client = client
    @now = now.utc
    @retry_wait = retry_wait
  end

  def perform
    raise Error, 'Cópia externa sem bucket ou chave configurados.' unless settings.configured?

    Dir.mktmpdir('chatwoot-db-backup') do |dir|
      path = File.join(dir, 'copia.dump')
      DatabaseBackups::PgTools.dump(path)
      File.chmod(0o600, path)
      tables = DatabaseBackups::PgTools.verify(path)
      size = File.size(path)
      key = object_key
      upload(path, key, tables)
      confirm_upload!(key, size)
      pruned, prune_error = prune_after_upload
      Result.new(key: key, bytes: size, tables: tables, pruned: pruned, prune_error: prune_error)
    end
  end

  # Deletes copies older than the retention. Returns how many files (versions) it removed.
  def prune
    cutoff = now - settings.retention_days.days
    entries = backup_versions
    keep = newest_keys(entries)
    old = entries.select { |entry| keep.exclude?(entry[:key]) && expired?(entry, cutoff) }
    old.each { |entry| delete(entry) }
    old.size
  end

  private

  attr_reader :settings, :now

  def client
    @client ||= settings.s3_client
  end

  def prefix
    settings.prefix
  end

  # The copy is already safe in the bucket: a failed cleanup is reported on its own.
  def prune_after_upload
    [prune, nil]
  rescue StandardError => e
    [nil, "#{e.class.name.demodulize}: #{e.message}".squish.truncate(300)]
  end

  def newest_keys(entries)
    entries.map { |entry| entry[:key] }.uniq.max_by(MIN_KEEP) { |key| self.class.stamp_of(key, prefix) }
  end

  def expired?(entry, cutoff)
    return false unless self.class.stamp_of(entry[:key], prefix) < cutoff

    entry[:last_modified].nil? || entry[:last_modified] < cutoff
  end

  def object_key
    sha = GIT_HASH.to_s.downcase[0, 12]
    suffix = sha.match?(/\A[0-9a-f]{7,12}\z/) ? "-#{sha}" : ''
    "#{prefix}/#{now.strftime('%Y/%m/%d')}/chatwoot-db-#{now.strftime('%Y%m%dT%H%M%SZ')}#{suffix}.dump"
  end

  def upload(path, key, tables)
    md5 = Digest::MD5.file(path).base64digest
    sha256 = Digest::SHA256.file(path).hexdigest
    attempts = 0
    begin
      attempts += 1
      File.open(path, 'rb') do |file|
        client.put_object(bucket: settings.bucket, key: key, body: file, content_md5: md5,
                          content_type: 'application/octet-stream',
                          metadata: { 'sha256' => sha256, 'tables' => tables.to_s })
      end
    rescue Aws::S3::Errors::ServiceError, Seahorse::Client::NetworkingError => e
      raise Error, "Envio ao bucket falhou: #{e.class.name.demodulize}" if attempts >= UPLOAD_ATTEMPTS

      sleep(@retry_wait * attempts) if @retry_wait.positive?
      retry
    end
  end

  def confirm_upload!(key, size)
    kept = client.head_object(bucket: settings.bucket, key: key).content_length
    raise Error, "O bucket guardou #{kept} bytes, a cópia tem #{size}." unless kept == size
  end

  def backup_versions
    list_versions
  rescue Aws::S3::Errors::NotImplemented
    list_current_objects
  end

  # Every version and delete marker in the folder, so an old copy really leaves the bucket.
  def list_versions
    entries = []
    client.list_object_versions(bucket: settings.bucket, prefix: "#{prefix}/").each do |page|
      (page.versions.to_a + page.delete_markers.to_a).each do |version|
        next unless self.class.stamp_of(version.key, prefix)

        entries << { key: version.key, version_id: version.version_id, last_modified: version.last_modified }
      end
    end
    entries
  end

  def list_current_objects
    entries = []
    client.list_objects_v2(bucket: settings.bucket, prefix: "#{prefix}/").each do |page|
      page.contents.each do |object|
        next unless self.class.stamp_of(object.key, prefix)

        entries << { key: object.key, version_id: nil, last_modified: object.last_modified }
      end
    end
    entries
  end

  def delete(entry)
    raise Error, "Recusado apagar fora da pasta de cópias: #{entry[:key]}" unless self.class.stamp_of(entry[:key], prefix)

    params = { bucket: settings.bucket, key: entry[:key] }
    params[:version_id] = entry[:version_id] if entry[:version_id].present?
    client.delete_object(params)
  end
end
