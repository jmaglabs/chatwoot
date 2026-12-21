require 'websocket/driver'

# A WebSocket over a plain IO, driven by hand (websocket-driver, already in the bundle through ActionCable):
# the bridge reads the IO when IO.select says so and feeds the bytes to #receive; JSON messages come out of
# the block given to #on_json. Used for both ends of a call answered by the AI:
#   TwilioVoice::Ai::SocketDriver.server(io, env)            Twilio's Media Stream (the hijacked Puma socket)
#   TwilioVoice::Ai::SocketDriver.client(io, url, headers)   OpenAI Realtime (TLS socket, see RealtimeSocket)
class TwilioVoice::Ai::SocketDriver
  READ_BYTES = 16 * 1024

  attr_reader :io, :url, :env

  def self.server(io, env)
    new(io, url: nil, env: env) { |socket| WebSocket::Driver.rack(socket, max_length: 2**22) }
  end

  def self.client(io, url, headers)
    # websocket-driver reads env on any socket that has it; a client has no request, so it gets an empty one.
    new(io, url: url, env: {}) do |socket|
      WebSocket::Driver.client(socket, max_length: 2**24).tap do |driver|
        headers.each { |name, value| driver.set_header(name, value) }
      end
    end
  end

  def initialize(io, url:, env:)
    @io = io
    @url = url
    @env = env
    @open = false
    @closed = false
    @driver = yield self
    @driver.on(:open) { @open = true }
    @driver.on(:close) { @closed = true }
    @driver.on(:message) { |event| message(event.data) }
  end

  def on_json(&block)
    @on_json = block
  end

  def start
    @driver.start
  end

  def open?
    @open && !@closed
  end

  def closed?
    @closed
  end

  # Called by websocket-driver with the bytes to send.
  def write(data)
    @io.write(data)
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
    @closed = true
  end

  def send_json(payload)
    @driver.text(payload.to_json) unless @closed
  end

  # Reads what the socket has now; false when it closed.
  def receive
    loop do
      data = @io.read_nonblock(READ_BYTES, exception: false)
      return !@closed if %i[wait_readable wait_writable].include?(data)

      if data.nil?
        @closed = true
        return false
      end

      @driver.parse(data)
      # TLS may hold decrypted bytes that IO.select does not see.
      break unless @io.respond_to?(:pending) && @io.pending.positive?
    end
    !@closed
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
    @closed = true
    false
  end

  def close
    @driver.close unless @closed
    @closed = true
    @io.close unless @io.closed?
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
    nil
  end

  private

  def message(data)
    payload = JSON.parse(data)
    @on_json&.call(payload) if payload.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end
end
