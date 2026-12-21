# Opens the OpenAI Realtime WebSocket of one call (GA interface, no beta header), with the account's key.
#
#   socket = TwilioVoice::Ai::RealtimeSocket.open(api_key: key, model: 'gpt-realtime-2.1-mini')
#   socket.send_json(type: 'session.update', session: {...})
#
# The TLS certificate is checked. The key goes only in the Authorization header of the handshake.
module TwilioVoice::Ai::RealtimeSocket
  HOST = 'api.openai.com'.freeze
  PORT = 443
  CONNECT_SECONDS = 5

  class Error < StandardError; end

  module_function

  def open(api_key:, model:)
    tcp = Socket.tcp(HOST, PORT, connect_timeout: CONNECT_SECONDS)
    ssl = tls(tcp)
    socket = TwilioVoice::Ai::SocketDriver.client(ssl, url(model), 'Authorization' => "Bearer #{api_key}")
    socket.start
    socket
  rescue SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError, Timeout::Error => e
    tcp&.close
    raise Error, e.class.name
  end

  def url(model)
    "wss://#{HOST}/v1/realtime?model=#{CGI.escape(model)}"
  end

  def tls(tcp)
    context = OpenSSL::SSL::SSLContext.new
    context.set_params(verify_mode: OpenSSL::SSL::VERIFY_PEER)
    ssl = OpenSSL::SSL::SSLSocket.new(tcp, context)
    ssl.hostname = HOST
    ssl.sync_close = true
    Timeout.timeout(CONNECT_SECONDS) { ssl.connect }
    ssl.post_connection_check(HOST)
    ssl
  end
end
