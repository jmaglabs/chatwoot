# Builds the Meta "interactive flow" payload of a message created by
# Whatsapp::Flows::SendService. The Flow is read again from the database, so a
# message can only send a published Flow of its own inbox.
class Whatsapp::Flows::InteractivePayload
  FLOW_MESSAGE_VERSION = '3'.freeze

  def initialize(channel, message)
    @channel = channel
    @message = message
  end

  def flow_message?
    attributes.present? && attributes['via'] == 'interactive'
  end

  def sendable?
    flow.present?
  end

  # The Flow was removed or unpublished after the agent chose it.
  def fail_unavailable!
    @message.update!(status: :failed, external_error: I18n.t('whatsapp_flows.errors.flow_not_published'))
    nil
  end

  def payload
    {
      type: 'flow',
      header: attributes['header'].present? ? { type: 'text', text: attributes['header'] } : nil,
      body: { text: @message.outgoing_content.presence || attributes['cta'] },
      footer: attributes['footer'].present? ? { text: attributes['footer'] } : nil,
      action: { name: 'flow', parameters: parameters }
    }.compact
  end

  private

  def parameters
    {
      flow_message_version: FLOW_MESSAGE_VERSION,
      flow_token: attributes['flow_token'],
      flow_id: flow.flow_id,
      flow_cta: attributes['cta'],
      flow_action: 'navigate',
      flow_action_payload: action_payload
    }.compact
  end

  def action_payload
    return if attributes['screen'].blank?

    { screen: attributes['screen'], data: attributes['data'].presence }.compact
  end

  def attributes
    @attributes ||= (@message.content_attributes || {}).with_indifferent_access[:whatsapp_flow]
  end

  def flow
    return @flow if defined?(@flow)

    @flow = WhatsappFlow.sendable.find_by(id: attributes['whatsapp_flow_id'], inbox_id: @channel.inbox&.id)
  end
end
