class Twilio::SendOnTwilioService < Base::SendOnChannelService
  def send_csat_template_message(phone_number:, content_sid:, content_variables: {})
    send_params = {
      to: phone_number,
      content_sid: content_sid
    }

    send_params[:content_variables] = content_variables.to_json if content_variables.present?
    send_params[:status_callback] = channel.send(:twilio_delivery_status_index_url) if channel.respond_to?(:twilio_delivery_status_index_url, true)

    # Add messaging service or from number
    send_params = send_params.merge(channel.send(:send_message_from))

    twilio_message = channel.send(:client).messages.create(**send_params)

    { success: true, message_id: twilio_message.sid }
  rescue Twilio::REST::TwilioError, Twilio::REST::RestError => e
    Rails.logger.error "Failed to send Twilio template message: #{e.message}"
    { success: false, error: e.message }
  end

  private

  def channel_class
    Channel::TwilioSms
  end

  def perform_reply
    return fail_outside_messaging_window if template_params.blank? && !message.conversation.can_reply?

    begin
      twilio_message = if template_params.present?
                         send_template_message
                       else
                         channel.send_message(**message_params)
                       end
    rescue Twilio::REST::TwilioError, Twilio::REST::RestError => e
      Messages::StatusUpdateService.new(message, 'failed', e.message).perform
    end
    message.update!(source_id: twilio_message.sid) if twilio_message
  end

  # Only WhatsApp numbers have a window; SMS always passes.
  def fail_outside_messaging_window
    message.update!(status: :failed, external_error: I18n.t('errors.whatsapp.message_outside_messaging_window'))
  end

  def send_template_message
    content_sid, content_variables = process_template_params

    if content_sid.blank?
      message.update!(status: :failed, external_error: 'Template not found')
      return nil
    end

    send_params = {
      to: contact_inbox.source_id,
      content_sid: content_sid
    }

    send_params[:content_variables] = content_variables.to_json if content_variables.present?
    send_params[:status_callback] = channel.send(:twilio_delivery_status_index_url) if channel.respond_to?(:twilio_delivery_status_index_url, true)

    # Add messaging service or from number
    send_params = send_params.merge(channel.send(:send_message_from))

    channel.send(:client).messages.create(**send_params)
  end

  def template_params
    message.additional_attributes && message.additional_attributes['template_params']
  end

  def process_template_params
    return [nil, nil] if template_params.blank?

    Twilio::TemplateProcessorService.new(
      channel: channel,
      template_params: template_params,
      message: message
    ).call
  end

  def message_params
    location = SharedAttachments::Outgoing.for(message)
    return location_params(location) if location&.location?

    {
      body: message.outgoing_content,
      to: contact_inbox.source_id,
      media_url: attachments
    }
  end

  # https://www.twilio.com/docs/whatsapp/message-features#location-messages
  def location_params(location)
    action = "geo:#{location.latitude_text},#{location.longitude_text}"
    action += "|#{location.address}" if location.name && location.address
    { body: location.title, to: contact_inbox.source_id, persistent_action: [action] }
  end

  def attachments
    message.attachments.map(&:download_url)
  end

  def inbox
    @inbox ||= message.inbox
  end

  def channel
    @channel ||= inbox.channel
  end

  def outgoing_message?
    message.outgoing? || message.template?
  end
end
