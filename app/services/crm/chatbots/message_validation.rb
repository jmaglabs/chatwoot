# The file and the WhatsApp template of a message block (see Crm::Chatbots::Validator).
#
#   "media": { "blob_id": 12, "file_type": "image", "name": "cardapio.jpg" }
#   "whatsapp_template": { "inbox_id": 3, "content": "Oi {{1}}", "template_params": { "name", "language", "category",
#                          "namespace", "processed_params" } }
#
# The template is what goes out when the 24 hours of WhatsApp are over.
module Crm::Chatbots::MessageValidation
  private

  def check_message(block)
    check_text(block, block['text'], required: block['media'].nil?)
    check_media(block, block['media']) unless block['media'].nil?
    check_whatsapp_template(block, block['whatsapp_template']) unless block['whatsapp_template'].nil?
  end

  def check_media(block, media)
    valid = media.is_a?(Hash) && Crm::Chatbots::Media::FILE_TYPES.include?(media['file_type']) &&
            text?(media['name'], Crm::Chatbots::Media::NAME_MAX) && Crm::Chatbots::Media.blob(@chatbot, media['blob_id']).present?
    add(block['id'], :media) unless valid
  end

  def check_whatsapp_template(block, template)
    channel = template.is_a?(Hash) && whatsapp_channel(template['inbox_id'])
    params = channel && template['template_params']
    max = Crm::Chatbots::ContentValidation::TEXT_MAX
    complete = params && text?(template['content'], max) && Whatsapp::TemplateCompleteness.complete?(channel, params)
    return add(block['id'], :whatsapp_template) unless complete

    template_values(params['processed_params']).each { |value| check_text(block, value, max: Crm::Chatbots::ContentValidation::VALUE_MAX) }
  end

  def whatsapp_channel(inbox_id)
    return unless inbox_id.is_a?(Integer)

    @account.inboxes.find_by(id: inbox_id, channel_type: 'Channel::Whatsapp')&.channel
  end

  # Every text typed for the template, in any part of it.
  def template_values(value)
    case value
    when Hash then value.values.flat_map { |item| template_values(item) }
    when Array then value.flat_map { |item| template_values(item) }
    when String then [value]
    else []
    end
  end
end
