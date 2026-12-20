# "typing…" in the customer's WhatsApp while an AI agent prepares its answer
# (Crm::AiAgents::Responder). Only when the inbox turned it on (inboxes.
# ai_typing_indicator, off by default) and its provider has it: WhatsApp Cloud API
# and WAHA. It never changes what the AI answers, and a failure never stops it.
#
#   typing = Crm::AiAgents::CustomerTyping.new(conversation)
#   typing.start   # again later keeps it on (Meta shows it for up to 25 s)
#   typing.stop    # nothing went out: hides it at once (WAHA; Meta hides it alone)
class Crm::AiAgents::CustomerTyping
  PROVIDERS = %w[whatsapp_cloud waha].freeze
  # Meta keeps it 25 s: a new call after this keeps it on while the model works.
  REFRESH_AFTER = 20.seconds

  def self.supported?(inbox)
    channel = inbox&.channel
    channel.is_a?(Channel::Whatsapp) && PROVIDERS.include?(channel.provider)
  end

  def initialize(conversation)
    @conversation = conversation
  end

  def start
    return unless enabled?
    return if @started_at && @started_at > REFRESH_AFTER.ago

    @started_at = Time.current
    safely { provider.send_typing_indicator(source_id, last_incoming_source_id) }
  end

  def stop
    return if @started_at.nil?

    @started_at = nil
    safely { provider.stop_typing_indicator(source_id) }
  end

  private

  def enabled?
    return @enabled unless @enabled.nil?

    inbox = @conversation.inbox
    @enabled = inbox.ai_typing_indicator? && self.class.supported?(inbox) && source_id.present?
  end

  def provider
    @provider ||= @conversation.inbox.channel.provider_service
  end

  def source_id
    @conversation.contact_inbox&.source_id
  end

  # The newest customer message that came from WhatsApp (its wamid on Cloud).
  def last_incoming_source_id
    @conversation.messages.incoming.where.not(source_id: [nil, '']).reorder(id: :desc).pick(:source_id)
  end

  def safely
    yield
  rescue StandardError => e
    Rails.logger.warn("[CRM AI customer typing] #{e.class}: #{e.message.to_s.truncate(120)}")
    false
  end
end
