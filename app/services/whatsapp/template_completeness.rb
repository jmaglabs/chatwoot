# Whether a WhatsApp template picked on a form can really be sent: it is still
# approved in the inbox and every value it asks for is filled. Used by the
# automation rules and the chatbots.
#
#   Whatsapp::TemplateCompleteness.complete?(channel, { 'name' => 'oi', 'language' => 'pt_BR', 'processed_params' => {...} })
module Whatsapp::TemplateCompleteness
  module_function

  def complete?(channel, template)
    return false unless template.is_a?(Hash)

    processed_params = template['processed_params'] || {}
    approved = approved_template(channel, template)
    processed_params.is_a?(Hash) && approved.present? && values_filled?(approved['components'] || [], processed_params)
  end

  # Matches the send path's lookup, so a template is accepted only when it can actually be sent.
  def approved_template(channel, template)
    channel.message_templates.find do |candidate|
      candidate['name'] == template['name'] && candidate['status'].to_s.casecmp?('approved') &&
        candidate['language'].to_s.casecmp?(template['language'].to_s)
    end
  end

  def values_filled?(components, processed_params)
    body = components.find { |component| component['type'] == 'BODY' }
    header = components.find { |component| component['type'] == 'HEADER' }
    header_keys = %w[IMAGE VIDEO DOCUMENT].include?(header&.dig('format')) ? %w[media_url media_type] : variables(header)

    values_present?(processed_params['body'], variables(body)) && values_present?(processed_params['header'], header_keys)
  end

  def variables(component)
    component&.dig('text').to_s.scan(/{{([^}]+)}}/).flatten.map(&:strip).uniq
  end

  def values_present?(values, keys)
    return true if keys.empty?

    values.is_a?(Hash) && keys.all? { |key| values[key].present? }
  end
end
