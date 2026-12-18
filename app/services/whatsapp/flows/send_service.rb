# Sends a published WhatsApp Flow to the conversation contact as an interactive
# message (inside the 24 hour window). Outside the window, Meta only accepts an
# approved template with a FLOW button, so this service refuses and the agent is
# pointed to the templates.
#
# The message is created here and delivered by the usual SendReplyJob; the
# WhatsApp Cloud provider builds the Meta payload from content_attributes.whatsapp_flow.
class Whatsapp::Flows::SendService
  class Error < StandardError; end

  LIMITS = { header: 60, body: 1024, footer: 60, cta: 30 }.freeze
  MAX_DATA_BYTES = 10.kilobytes
  MAX_DATA_KEYS = 50

  def initialize(conversation:, user:, params:)
    @conversation = conversation
    @user = user
    @params = params.to_h.with_indifferent_access
  end

  def perform
    validate!
    Messages::MessageBuilder.new(@user, @conversation, {
                                   content: text(:body),
                                   content_attributes: { whatsapp_flow: flow_attributes }
                                 }).perform
  end

  private

  def validate!
    raise_error('not_cloud_inbox') unless cloud_inbox?
    raise_error('outside_window') unless @conversation.can_reply?
    validate_flow!
    validate_texts!
    validate_data!
  end

  def validate_flow!
    raise_error('flow_not_found') if flow.nil?
    raise_error('flow_not_published') unless flow.sendable?
    raise_error('screen_required') if screen.blank?
    raise_error('screen_invalid') if flow.screen_ids.any? && flow.screen_ids.exclude?(screen)
  end

  def validate_texts!
    raise_error('body_required') if text(:body).blank?
    raise_error('cta_required') if text(:cta).blank?
    LIMITS.each { |field, max| raise_error("#{field}_too_long", max: max) if text(field).to_s.length > max }
  end

  def validate_data!
    raise_error('data_invalid') unless data.is_a?(Hash)
    raise_error('data_invalid') if data.size > MAX_DATA_KEYS || data.to_json.bytesize > MAX_DATA_BYTES
  end

  def flow_attributes
    {
      whatsapp_flow_id: flow.id,
      flow_id: flow.flow_id,
      name: flow.name,
      flow_token: WhatsappFlow.build_token(flow.flow_id),
      header: text(:header),
      footer: text(:footer),
      cta: text(:cta),
      screen: screen,
      data: data.presence,
      via: 'interactive'
    }.compact
  end

  def flow
    return @flow if defined?(@flow)

    @flow = WhatsappFlow.visible.find_by(inbox_id: @conversation.inbox_id, id: @params[:whatsapp_flow_id])
  end

  def cloud_inbox?
    channel = @conversation.inbox.channel
    channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'
  end

  def text(field)
    @params[field].to_s.strip.presence
  end

  def screen
    text(:screen)
  end

  def data
    @data ||= begin
      raw = @params[:data]
      raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
      raw.presence || {}
    end
  end

  def raise_error(key, **)
    raise Error, I18n.t("whatsapp_flows.errors.#{key}", **)
  end
end
