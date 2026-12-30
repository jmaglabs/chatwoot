# Runs when a contact submits a WhatsApp Flow (nfm_reply), before the message is
# saved. It ties the answer to the Flow (through the quoted message or the
# flow_token), stores the field labels and option titles used to show it, and
# copies the answers the administrator mapped to the contact.
#
# Never raises: a problem here must not drop the customer message.
class Whatsapp::Flows::ResponseProcessor
  MAX_VALUE_LENGTH = 255

  def initialize(inbox:, message:, contact:)
    @inbox = inbox
    @message = message
    @contact = contact
  end

  def perform
    response = @message.content_attributes[:whatsapp_flow_response]
    return if response.blank? || flow.nil?

    answers = response[:response_json].is_a?(Hash) ? response[:response_json] : {}
    details = { whatsapp_flow_id: flow.id, flow_name: flow.name, field_labels: labels_for(answers),
                field_options: options_for(answers), copied_fields: copy_to_contact(answers) }
    @message.content_attributes = @message.content_attributes.merge(whatsapp_flow_response: response.merge(details.compact_blank))
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP_FLOWS] response not processed inbox_id=#{@inbox.id}: #{e.class} #{e.message}")
  end

  private

  def flow
    return @flow if defined?(@flow)

    @flow = flow_from_quoted_message || flow_from_token
  end

  def flow_from_quoted_message
    quoted_id = @message.content_attributes[:in_reply_to]
    return if quoted_id.blank?

    details = @message.conversation.messages.find_by(id: quoted_id)&.content_attributes&.dig(:whatsapp_flow)
    return if details.blank?

    flows.find_by(id: details[:whatsapp_flow_id]) || flows.find_by(flow_id: details[:flow_id].to_s)
  end

  def flow_from_token
    token = @message.content_attributes.dig(:whatsapp_flow_response, :response_json, :flow_token)
    meta_flow_id = WhatsappFlow.meta_flow_id_from_token(token)
    flows.find_by(flow_id: meta_flow_id) if meta_flow_id.present?
  end

  def flows
    WhatsappFlow.where(inbox_id: @inbox.id)
  end

  def labels_for(answers)
    answers.keys.each_with_object({}) do |key, labels|
      label = flow.label_for(key)
      labels[key] = label if label
    end
  end

  def options_for(answers)
    answers.keys.each_with_object({}) do |key, options|
      titles = flow.field_options.is_a?(Hash) ? flow.field_options[key.to_s] : nil
      options[key] = titles if titles.present?
    end
  end

  def copy_to_contact(answers)
    return [] if @contact.blank? || flow.contact_mapping.blank?

    copy_mapped_fields(answers)
  rescue StandardError => e
    @contact.restore_attributes
    Rails.logger.warn("[WHATSAPP_FLOWS] contact not updated contact_id=#{@contact.id}: #{e.class} #{e.message}")
    []
  end

  def copy_mapped_fields(answers)
    copied = flow.contact_mapping.filter_map do |field, target|
      value = readable_value(field, answers[field])
      next if value.nil?

      field if assign(target, value)
    end
    Crm::Ai::PersonProof.typed_changes(@contact)
    @contact.save! if copied.any? && @contact.changed?
    copied
  end

  def assign(target, value)
    case target
    when 'name'
      @contact.name = value.to_s
      true
    when 'email' then assign_email(value.to_s)
    when 'phone' then assign_phone(value.to_s)
    else assign_custom_attribute(target, value)
    end
  end

  def assign_email(value)
    return false unless value.match?(URI::MailTo::EMAIL_REGEXP)
    return false if email_taken?(value)

    @contact.email = value
    true
  end

  def assign_custom_attribute(target, value)
    key = target.to_s.delete_prefix(WhatsappFlow::CUSTOM_ATTRIBUTE_PREFIX)
    @contact.custom_attributes = (@contact.custom_attributes || {}).merge(key => value)
    true
  end

  # Only fills an empty phone: on WhatsApp the contact usually has one already.
  # Numbers without a country code are read as Brazilian (10 or 11 digits).
  def assign_phone(value)
    return false if @contact.phone_number.present?

    phone = normalized_phone(value)
    return false if phone.nil? || phone_taken?(phone)

    @contact.phone_number = phone
    true
  end

  def normalized_phone(value)
    digits = value.gsub(/\D/, '')
    digits = "55#{digits}" if !value.strip.start_with?('+') && digits.length.between?(10, 11)
    phone = "+#{digits}"
    phone if phone.match?(/\A\+[1-9]\d{9,14}\z/)
  end

  def phone_taken?(phone)
    @inbox.account.contacts.where.not(id: @contact.id).exists?(phone_number: phone)
  end

  def email_taken?(value)
    @inbox.account.contacts.where.not(id: @contact.id).exists?(['LOWER(email) = ?', value.downcase])
  end

  # Option ids become their titles; lists become "a, b"; text is cut to 255 characters.
  # Yes/no answers stay true or false, for checkbox attributes.
  def readable_value(field, value)
    return value if [true, false].include?(value)

    values = Array.wrap(value).map { |item| flow.option_title(field, item) || item }
    return if values.empty? || values.any?(Enumerable)

    values.map(&:to_s).join(', ').strip.first(MAX_VALUE_LENGTH).presence
  end
end
