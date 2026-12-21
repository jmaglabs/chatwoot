# "Localização" and "Contato" of the reply box: attachments without a file that
# go out as the native location and contact messages of the channel.
module SharedAttachments
  class Error < StandardError; end

  LOCATION = 'location'.freeze
  CONTACT = 'contact'.freeze

  module_function

  # What this inbox can send natively. No text fallback: an empty list hides the options.
  def kinds_for(inbox)
    channel = inbox.channel
    return [LOCATION, CONTACT] if channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    []
  end
end
