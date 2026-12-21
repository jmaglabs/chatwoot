require 'websocket/driver'

# GET /twilio/voice/:webhook_token/media_stream: the Media Stream WebSocket Twilio opens for a call the AI
# answers (<Connect><Stream>, see TwilioVoice::Twiml.ai_stream). Runs inside Puma, like ActionCable: the
# socket is taken from Puma (rack.hijack) and a thread of its own relays the call (TwilioVoice::Ai::Bridge),
# so no Puma thread stays busy while the call lasts and no new service or port is needed.
#
# Who may open it: anyone who knows the inbox URL can try, but the bridge only answers a stream whose
# `start` carries the signed token of that call (TwilioVoice::Ai::StreamToken); others are closed.
module TwilioVoice::Ai::StreamEndpoint
  # Calls answered by the AI at the same time in one process; more ring the agents (the token is refused).
  MAX_CALLS = ENV.fetch('TWILIO_VOICE_AI_MAX_CALLS', 20).to_i
  @active = 0
  @lock = Mutex.new

  class << self
    def call(env)
      return [426, { 'content-type' => 'text/plain' }, ['Upgrade Required']] unless WebSocket::Driver.websocket?(env)

      token = env.dig('action_dispatch.request.path_parameters', :webhook_token).to_s
      channel_id = Channel::TwilioVoice.where(webhook_token: token).pick(:id) if token.present?
      return [404, { 'content-type' => 'text/plain' }, ['Not Found']] if channel_id.nil?
      return [503, { 'content-type' => 'text/plain' }, ['Busy']] unless env['rack.hijack'] && reserve

      start(env, channel_id)
      [-1, {}, []]
    end

    def active
      @lock.synchronize { @active }
    end

    private

    def start(env, channel_id)
      io = env['rack.hijack'].call
      io = env['rack.hijack_io'] unless io.respond_to?(:read_nonblock)
      twilio = TwilioVoice::Ai::SocketDriver.server(io, env)
      twilio.start
      Thread.new do
        TwilioVoice::Ai::Bridge.new(channel_id: channel_id, twilio: twilio).run
      ensure
        release
      end
    rescue StandardError
      release
      raise
    end

    def reserve
      @lock.synchronize do
        next false if @active >= MAX_CALLS

        @active += 1
      end
    end

    def release
      @lock.synchronize { @active -= 1 if @active.positive? }
    end
  end
end
