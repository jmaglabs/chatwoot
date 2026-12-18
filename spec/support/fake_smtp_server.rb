require 'socket'
require 'openssl'

# A small SMTP server on 127.0.0.1 for specs, so sending is tested for real without reaching the internet.
#   tls: :none, :starttls or :implicit (with a self-signed certificate)
#   replies: answers that replace the default ones, such as { 'AUTH' => '535 5.7.8 wrong password' }
#   silent: accepts the connection and never answers
class FakeSmtpServer
  attr_reader :port, :emails, :commands

  def self.run(**)
    server = new(**)
    yield server
  ensure
    server&.stop
  end

  def self.certificate
    @certificate ||= begin
      key = OpenSSL::PKey::RSA.new(2048)
      cert = OpenSSL::X509::Certificate.new
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=fake.test')
      cert.public_key = key.public_key
      cert.not_before = 1.hour.ago
      cert.not_after = 1.hour.from_now
      [key, cert.sign(key, OpenSSL::Digest.new('SHA256'))]
    end
  end

  def initialize(tls: :none, replies: {}, silent: false)
    @tls = tls
    @replies = replies
    @silent = silent
    @emails = []
    @commands = []
    @socket = TCPServer.new('127.0.0.1', 0)
    @port = @socket.addr[1]
    @thread = Thread.new { accept_clients }
  end

  # User and password received through AUTH PLAIN.
  def credentials
    line = commands.find { |command| command.start_with?('AUTH PLAIN') }
    line && Base64.decode64(line.split.last).split("\0").last(2)
  end

  def stop
    @thread.kill
    @socket.close
  end

  private

  def accept_clients
    loop do
      client = @socket.accept
      begin
        serve(client)
      rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
        nil
      ensure
        client.close
      end
    end
  end

  def serve(client)
    return client.read if @silent

    client = secure(client) if @tls == :implicit
    client.print "220 fake.test ESMTP\r\n"
    talk(client)
  end

  def talk(client)
    while (line = client.gets&.strip)
      @commands << line
      verb = line[/\A\w+/]
      client.print "#{@replies[verb] || default_reply(verb)}\r\n"
      client = after_reply(client, verb) unless @replies[verb]
      return if verb == 'QUIT'
    end
  end

  def after_reply(client, verb)
    read_email(client) if verb == 'DATA'
    verb == 'STARTTLS' ? secure(client) : client
  end

  def default_reply(verb)
    case verb
    when 'EHLO' then @tls == :starttls ? "250-fake.test\r\n250-STARTTLS\r\n250 AUTH PLAIN LOGIN" : "250-fake.test\r\n250 AUTH PLAIN LOGIN"
    when 'AUTH' then '235 2.7.0 ok'
    when 'DATA' then '354 go ahead'
    when 'QUIT' then '221 bye'
    else '250 ok'
    end
  end

  def read_email(client)
    lines = []
    while (line = client.gets) && line != ".\r\n"
      lines << line
    end
    @emails << Mail.new(lines.join)
    client.print "250 queued\r\n"
  end

  def secure(client)
    context = OpenSSL::SSL::SSLContext.new
    context.key, context.cert = self.class.certificate
    OpenSSL::SSL::SSLSocket.new(client, context).tap do |socket|
      socket.sync_close = true
      socket.accept
    end
  end
end
