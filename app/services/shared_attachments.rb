# "Localização" and "Contato" of the reply box: attachments without a file that
# go out as the native location and contact messages of the channel.
module SharedAttachments
  class Error < StandardError; end

  LOCATION = 'location'.freeze
  CONTACT = 'contact'.freeze
  BOTH = [LOCATION, CONTACT].freeze
  WHATSAPP_PROVIDERS = %w[whatsapp_cloud waha evolution uazapi zapi].freeze
  CONTACT_EXTRAS = %w[email company].freeze

  module_function

  # What this inbox can send natively. No text fallback: an empty list hides the options.
  # The screen has the same list (shareKindsFor in SharedAttachments/helpers.js).
  def kinds_for(inbox)
    channel = inbox.channel
    case channel
    when Channel::Whatsapp then WHATSAPP_PROVIDERS.include?(channel.provider) ? BOTH : []
    when Channel::Telegram then BOTH
    when Channel::Line then [LOCATION]
    when Channel::TwilioSms then channel.whatsapp? ? [LOCATION] : []
    else []
    end
  end

  # What a contact can carry besides name and phone. Z-API only takes those two.
  def contact_extras_for(inbox)
    return [] if kinds_for(inbox).exclude?(CONTACT) || inbox.channel.try(:provider) == 'zapi'

    CONTACT_EXTRAS
  end
end
