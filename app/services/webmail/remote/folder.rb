# One folder of the provider. The browser gets a short digest of the name as
# id, so names chosen by the person stay out of addresses and logs, and an id
# only opens a folder that is really in the list.
class Webmail::Remote::Folder
  ROLE_ATTRIBUTES = { sent: 'sent', drafts: 'drafts', junk: 'junk', trash: 'trash', archive: 'archive' }.freeze
  # Outlook does not flag its archive folder.
  ARCHIVE_NAMES = ['archive', 'arquivo morto'].freeze
  # In the order they show, before the other folders.
  ROLES = %w[inbox drafts sent archive junk trash].freeze
  # Outlook creates these for its own use; they only show when they have something.
  HIDDEN_WHEN_EMPTY = ['notes', 'anotações', 'outbox', 'caixa de saída'].freeze

  attr_reader :imap_name, :delimiter, :attributes

  def self.from_imap(entry)
    new('imap_name' => entry.name, 'delimiter' => entry.delim, 'attributes' => entry.attr.map { |attribute| attribute.to_s.downcase })
  end

  def initialize(data)
    @imap_name = data['imap_name']
    @delimiter = data['delimiter']
    @attributes = data['attributes']
  end

  def as_json(*)
    { 'imap_name' => imap_name, 'delimiter' => delimiter, 'attributes' => attributes }
  end

  def id
    @id ||= Digest::SHA256.hexdigest(imap_name).first(16)
  end

  def selectable?
    attributes.exclude?('noselect') && attributes.exclude?('nonexistent')
  end

  def role
    return 'inbox' if imap_name.casecmp?('inbox')

    flagged = ROLE_ATTRIBUTES.find { |attribute, _role| attributes.include?(attribute.to_s) }
    return flagged.last if flagged

    'archive' if ARCHIVE_NAMES.include?(full_name.downcase)
  end

  # Everything below the parent folder, which has to be in the list.
  def name_under(parent)
    parent ? decode(imap_name.delete_prefix("#{parent.imap_name}#{delimiter}")) : full_name
  end

  def full_name
    @full_name ||= decode(imap_name)
  end

  def inside?(other)
    delimiter.present? && other != self && imap_name.start_with?("#{other.imap_name}#{delimiter}")
  end

  def hidden_when_empty?
    HIDDEN_WHEN_EMPTY.include?(full_name.downcase)
  end

  private

  # Folder names travel in modified UTF-7.
  def decode(name)
    Net::IMAP.decode_utf7(name).dup.force_encoding(Encoding::UTF_8).scrub
  rescue EncodingError
    name.dup.force_encoding(Encoding::UTF_8).scrub
  end
end
