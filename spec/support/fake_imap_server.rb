require 'socket'

# A small IMAP server on 127.0.0.1 for the specs of the email fetch. The real client talks to it,
# so a spec sees what a provider sees: every session that was opened and the ones nobody closed.
# It only knows the commands that read a mailbox.
#   replies: answers that replace the default ones, such as { 'SELECT' => 'BAD Not connected.' }.
#            With :silence the command is never answered. They can change while the server runs.
class FakeImapServer
  CAPABILITY = 'IMAP4rev1 SASL-IR AUTH=PLAIN AUTH=XOAUTH2'.freeze
  Email = Struct.new(:raw, :date)

  attr_reader :port, :commands, :replies

  def self.run(**)
    server = new(**)
    yield server
  ensure
    server&.stop
  end

  def initialize(replies: {})
    @replies = replies
    @emails = []
    @commands = []
    @sessions = []
    @lock = Mutex.new
    @socket = TCPServer.new('127.0.0.1', 0)
    @port = @socket.addr[1]
    @thread = Thread.new { accept_clients }
  end

  # Settings of an email channel that reads this server.
  def channel_attributes
    { imap_enabled: true, imap_address: '127.0.0.1', imap_port: port, imap_enable_ssl: false,
      imap_login: 'email@example.com', imap_password: 'random-password', imap_authentication: 'plain' }
  end

  # `date` is the day the server received the email, which is what SEARCH SINCE looks at.
  def add_email(date:, subject: 'Hello', message_id: "#{SecureRandom.hex(4)}@example.com")
    mail = Mail.new(from: 'Ana Souza <ana@example.com>', to: 'support@example.com', subject: subject,
                    message_id: "<#{message_id}>", date: date, body: 'Hi there')
    @emails << Email.new(mail.to_s, date)
    message_id
  end

  def count(verb)
    commands.count(verb)
  end

  def sessions
    @lock.synchronize { @sessions.size }
  end

  # Sessions that are still open on the server. It takes a moment to see a client leave.
  def open_sessions(wait: 1)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
    sleep 0.01 while alive_sessions.positive? && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    alive_sessions
  end

  def stop
    @thread.kill
    @lock.synchronize { @sessions.each(&:kill) }
    @socket.close
  end

  private

  def alive_sessions
    @lock.synchronize { @sessions.count(&:alive?) }
  end

  def accept_clients
    loop do
      client = @socket.accept
      @lock.synchronize { @sessions << Thread.new { serve(client) } }
    end
  end

  def serve(client)
    client.print "* OK [CAPABILITY #{CAPABILITY}] ready\r\n"
    while (line = client.gets&.chomp)
      tag, verb, arguments = line.split(' ', 3)
      break if answer(client, tag, verb.to_s.upcase, arguments.to_s) == :bye
    end
  rescue IOError, SystemCallError
    nil
  ensure
    client.close
  end

  def answer(client, tag, verb, arguments)
    @commands << verb
    read_credentials(client) if verb == 'AUTHENTICATE' && arguments.exclude?(' ')
    reply = @replies[verb]
    return if reply == :silence

    client.print(reply ? "#{tag} #{reply}\r\n" : default_reply(tag, verb, arguments))
    :bye if verb == 'LOGOUT'
  end

  # The client sends the credentials on a line of their own when they do not come with the command.
  def read_credentials(client)
    client.print "+ \r\n"
    client.gets
  end

  def default_reply(tag, verb, arguments)
    case verb
    when 'CAPABILITY' then "* CAPABILITY #{CAPABILITY}\r\n#{tag} OK done\r\n"
    when 'AUTHENTICATE', 'LOGIN' then "#{tag} OK signed in\r\n"
    when 'SELECT' then "* #{@emails.size} EXISTS\r\n#{tag} OK [READ-WRITE] done\r\n"
    when 'SEARCH' then "#{['* SEARCH', *positions_since(arguments)].join(' ')}\r\n#{tag} OK done\r\n"
    when 'FETCH' then "#{fetched(arguments)}#{tag} OK done\r\n"
    when 'LOGOUT' then "* BYE bye\r\n#{tag} OK done\r\n"
    else "#{tag} BAD unknown command\r\n"
    end
  end

  def positions_since(arguments)
    since = Date.parse(arguments.split.last)
    @emails.each_index.select { |index| @emails[index].date.to_date >= since }.map { |index| index + 1 }
  end

  def fetched(arguments)
    set, item = arguments.split(' ', 2)
    name = item.include?('HEADER') ? 'BODY[HEADER]' : 'BODY[]'
    positions(set).filter_map do |position|
      email = @emails[position - 1]
      next if email.nil?

      text = name == 'BODY[]' ? email.raw : "#{email.raw.split("\r\n\r\n", 2).first}\r\n\r\n"
      "* #{position} FETCH (#{name} {#{text.bytesize}}\r\n#{text})\r\n"
    end.join
  end

  # A sequence set: 2 or 1,4 or 1:3.
  def positions(set)
    set.split(',').flat_map do |part|
      first, last = part.split(':').map(&:to_i)
      (first..(last || first)).to_a
    end
  end
end
