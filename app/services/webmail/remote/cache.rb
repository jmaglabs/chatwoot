# Short memory, in Redis, of what the provider answered for an inbox. The key
# changes with the IMAP account, so a reconnected inbox never shows the folders
# of the previous one. Without Redis the page only gets slower.
class Webmail::Remote::Cache
  KEY = 'WEBMAIL::REMOTE::%<inbox_id>d::%<account>s::%<name>s'.freeze

  def initialize(inbox)
    @inbox = inbox
  end

  def read(name)
    raw = Redis::Alfred.get(key(name))
    raw.present? ? JSON.parse(raw) : nil
  rescue StandardError
    nil
  end

  def write(name, value, expires_in:)
    Redis::Alfred.set(key(name), value.to_json, ex: expires_in.to_i)
  rescue StandardError => e
    Rails.logger.warn "[Webmail::Remote] Could not save the cache of inbox #{@inbox.id}: #{e.class}"
  end

  def delete(name)
    Redis::Alfred.delete(key(name))
  rescue StandardError
    nil
  end

  # false, without running the block, when someone else is already doing it.
  def with_lock(name, timeout, &)
    Redis::LockManager.new.with_lock(key("#{name}::LOCK"), timeout.to_i, &)
  end

  private

  def key(name)
    format(KEY, inbox_id: @inbox.id, account: account_digest, name: name)
  end

  def account_digest
    channel = @inbox.channel
    @account_digest ||= Digest::SHA256.hexdigest([channel.imap_address, channel.imap_port, channel.imap_login].join('|')).first(12)
  end
end
