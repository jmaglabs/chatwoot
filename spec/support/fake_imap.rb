require 'net/imap'

# Mail server for the Webmail folder specs. It only knows the reading commands:
# anything that would change the mailbox of the person is a NoMethodError.
class FakeImap
  Folder = Struct.new(:name, :attributes, :emails, :uid_validity, :delimiter)
  Email = Struct.new(:uid, :raw, :date, :flags, :bytes)

  attr_reader :commands, :folders
  attr_accessor :accepts_accents, :broken_folders

  def initialize
    @folders = {}
    @commands = []
    @broken_folders = []
  end

  # The name is written as people read it; servers send it in modified UTF-7.
  def add_folder(name, attributes: [], uid_validity: 7, delimiter: '/')
    imap_name = Net::IMAP.encode_utf7(name).force_encoding('UTF-8')
    @folders[imap_name] = Folder.new(imap_name, attributes, [], uid_validity, delimiter)
  end

  def add_email(folder_name, date: Time.zone.at(1_700_000_000), flags: [], **email)
    folder = @folders.fetch(Net::IMAP.encode_utf7(folder_name).force_encoding('UTF-8'))
    raw = email[:raw] || email_text(**email.except(:size))
    uid = (folder.emails.map(&:uid).max || 100) + 1
    folder.emails << Email.new(uid, raw, date, flags, email[:size] || raw.bytesize)
    "#{folder.uid_validity}-#{uid}"
  end

  def email_text(subject: 'Hello', from: 'Ana Souza <ana@example.com>', to: 'support@example.com', message_id: nil, body: 'Hi there')
    message_id ||= "#{SecureRandom.hex(4)}@example.com"
    Mail.new(from: from, to: to, subject: subject, message_id: "<#{message_id}>", body: body, charset: 'UTF-8').to_s
  end

  def count(command)
    commands.count { |name, *_args| name == command }
  end

  def authenticate(*)
    record(:authenticate, *)
  end

  def login(*)
    record(:login, *)
  end

  def logout
    record(:logout)
  end

  def disconnect
    record(:disconnect)
  end

  def list(_reference, _pattern)
    record(:list)
    folders.values.map { |folder| Net::IMAP::MailboxList.new(folder.attributes, folder.delimiter, folder.name) }
  end

  def status(name, attributes)
    record(:status, name)
    refuse('STATUS failed') if broken_folders.include?(name)
    emails = folders.fetch(name).emails
    { 'MESSAGES' => emails.size, 'UNSEEN' => emails.count { |email| email.flags.exclude?(:Seen) } }.slice(*attributes)
  end

  def examine(name)
    record(:examine, name)
    @current = folders[name] || refuse('Mailbox does not exist')
  end

  def responses(type)
    { 'UIDVALIDITY' => [@current.uid_validity], 'UIDNEXT' => [(@current.emails.map(&:uid).max || 0) + 1], 'EXISTS' => [@current.emails.size] }[type]
  end

  def fetch(positions, attributes)
    record(:fetch, positions, attributes)
    @current.emails.each_with_index.filter_map { |email, index| data(email, index + 1) if positions.include?(index + 1) }
  end

  def uid_fetch(uids, attributes)
    record(:uid_fetch, uids, attributes)
    found = @current.emails.each_with_index.filter_map { |email, index| data(email, index + 1) if Array(uids).include?(email.uid) }
    found.presence
  end

  # Every group of the criteria is OR OR SUBJECT x FROM x TO x.
  def uid_search(criteria, charset = nil)
    record(:uid_search, criteria, charset)
    refuse('[BADCHARSET (US-ASCII)] The specified charset is not supported.') if charset && !accepts_accents
    terms = criteria.each_slice(8).map { |group| group[3].downcase }
    @current.emails.select { |email| terms.all? { |term| searchable(email).include?(term) } }.map(&:uid)
  end

  private

  def record(*command)
    @commands << command
    nil
  end

  def refuse(text)
    line = Net::IMAP::ResponseText.new(nil, text)
    raise Net::IMAP::NoResponseError, Net::IMAP::TaggedResponse.new('RUBY0001', 'NO', line, "RUBY0001 NO #{text}\r\n")
  end

  def searchable(email)
    mail = Mail.read_from_string(email.raw)
    [mail.subject, mail[:from]&.decoded, mail[:to]&.decoded].join(' ').downcase
  end

  def data(email, position)
    Net::IMAP::FetchData.new(position, {
                               'UID' => email.uid, 'FLAGS' => email.flags, 'RFC822.SIZE' => email.bytes,
                               'INTERNALDATE' => email.date.strftime('%d-%b-%Y %H:%M:%S %z'), 'BODY[]' => email.raw,
                               'BODY[HEADER.FIELDS (FROM TO SUBJECT DATE CONTENT-TYPE)]' => "#{email.raw.split(/\r?\n\r?\n/, 2).first}\r\n\r\n"
                             })
  end
end
