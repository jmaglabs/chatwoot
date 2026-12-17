# Templates with a FLOW button are how a Flow reaches a contact outside the 24
# hour window. When an agent sends one from a conversation, this adds the button
# component with a flow_token and records the Flow on the message, so the answer
# (nfm_reply) can be tied back to it. Meta does not require the component; without
# it the token is "unused".
class Whatsapp::Flows::TemplateButton
  def initialize(channel:, template:, message:)
    @channel = channel
    @template = template
    @message = message
  end

  def components
    return [] if @message.blank? || button.nil? || @channel.provider != 'whatsapp_cloud'

    token = WhatsappFlow.build_token(meta_flow_id.presence || 'template')
    record_on_message(token)
    [{ type: 'button', sub_type: 'flow', index: button_index.to_s,
       parameters: [{ type: 'action', action: { flow_token: token } }] }]
  end

  private

  def record_on_message(token)
    flow = meta_flow_id.present? ? WhatsappFlow.find_by(inbox_id: @channel.inbox&.id, flow_id: meta_flow_id) : nil
    details = {
      whatsapp_flow_id: flow&.id,
      flow_id: meta_flow_id.presence,
      name: flow&.name || button['text'],
      flow_token: token,
      cta: button['text'],
      screen: button['navigate_screen'],
      via: 'template'
    }.compact
    @message.update!(content_attributes: (@message.content_attributes || {}).merge('whatsapp_flow' => details))
  end

  def meta_flow_id
    button['flow_id'].to_s
  end

  def button
    flow_button&.first
  end

  def button_index
    flow_button&.last
  end

  def flow_button
    return @flow_button if defined?(@flow_button)

    buttons = Array(@template['components']).find { |component| component['type'] == 'BUTTONS' }&.dig('buttons')
    @flow_button = Array(buttons).each_with_index.find { |item, _index| item['type'] == 'FLOW' }
  end
end
