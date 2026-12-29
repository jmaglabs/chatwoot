# Folders the provider has for an email inbox, in the order they show. Listing
# is quick, counting is not (one request per folder), so the counts are kept
# apart and renewed by refresh_counts after the page is on screen.
class Webmail::Remote::FolderList
  LIST_CACHE = 'FOLDERS'.freeze
  COUNTS_CACHE = 'COUNTS'.freeze
  LIST_TTL = 10.minutes
  COUNTS_TTL = 1.hour
  COUNTS_FRESH_FOR = 2.minutes
  # What does not fit here is counted by the next request.
  COUNTING_TIME = 8.seconds
  LOCK_TIMEOUT = 20.seconds

  def initialize(inbox)
    @inbox = inbox
    @cache = Webmail::Remote::Cache.new(inbox)
  end

  # Raises when the folder is no longer there.
  def find!(id)
    folder = folders.find { |item| item.id == id } || reload.find { |item| item.id == id }
    raise Webmail::Remote::Error, :remote_folder_missing unless folder&.selectable?

    folder
  end

  def forget
    @cache.delete(LIST_CACHE)
  end

  # Rows for the menu: parents come right before their children.
  def rows
    visible = folders.reject { |folder| hidden?(folder) }
    parents = visible.index_with { |folder| visible.select { |other| folder.inside?(other) }.max_by { |other| other.imap_name.length } }
    children = visible.group_by { |folder| parents[folder] }
    branch(children, nil, 0)
  end

  def counts_pending?
    folders.any? { |folder| folder.selectable? && stale?(folder) }
  end

  def refresh_counts
    @cache.with_lock(COUNTS_CACHE, LOCK_TIMEOUT) do
      pending = folders.select { |folder| folder.selectable? && stale?(folder) }
      count(pending.sort_by { |folder| counts.dig(folder.id, 'at').to_i }) if pending.any?
    end
  end

  private

  def folders
    @folders ||= @cache.read(LIST_CACHE)&.map { |data| Webmail::Remote::Folder.new(data) } || reload
  end

  def reload
    @folders = Webmail::Remote::Client.open(@inbox, &:folders).map { |entry| Webmail::Remote::Folder.from_imap(entry) }
    @cache.write(LIST_CACHE, @folders, expires_in: LIST_TTL)
    @folders
  end

  def counts
    @counts ||= @cache.read(COUNTS_CACHE) || {}
  end

  def count(pending)
    deadline = COUNTING_TIME.from_now
    Webmail::Remote::Client.open(@inbox) do |client|
      pending.each do |folder|
        break if Time.current > deadline

        answer = client.counts(folder.imap_name)
        counts[folder.id] = { 'total' => answer&.dig('MESSAGES'), 'unread' => answer&.dig('UNSEEN'), 'at' => Time.current.to_i }
      end
    end
  ensure
    @cache.write(COUNTS_CACHE, counts, expires_in: COUNTS_TTL)
  end

  def stale?(folder)
    counts.dig(folder.id, 'at').to_i < COUNTS_FRESH_FOR.ago.to_i
  end

  # A folder that could not be counted shows: it may have something.
  def hidden?(folder)
    return false unless folder.hidden_when_empty?

    counted = counts[folder.id]
    counted.nil? || counted['total']&.zero?
  end

  def branch(children, parent, level)
    children.fetch(parent, []).sort_by { |folder| sort_key(folder) }.flat_map do |folder|
      [row(folder, parent, level)] + branch(children, folder, level + 1)
    end
  end

  def sort_key(folder)
    [Webmail::Remote::Folder::ROLES.index(folder.role) || Webmail::Remote::Folder::ROLES.size, I18n.transliterate(folder.full_name).downcase]
  end

  def row(folder, parent, level)
    {
      id: folder.id,
      name: folder.name_under(parent),
      role: folder.role,
      level: level,
      selectable: folder.selectable?,
      unread_count: counts.dig(folder.id, 'unread'),
      total_count: counts.dig(folder.id, 'total')
    }
  end
end
