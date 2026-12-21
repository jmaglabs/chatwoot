# WhatsApp providers that link a regular WhatsApp account by QR code through a third party API
# (besides WAHA, which has its own code): Evolution API, Uazapi and Z-API. They share one layer
# (Whatsapp::Qr::*); only the adapter of each provider knows its routes and payloads.
module Whatsapp::Qr::Providers
  ADAPTERS = {
    'evolution' => 'Whatsapp::Qr::Evolution::Adapter',
    'uazapi' => 'Whatsapp::Qr::Uazapi::Adapter',
    'zapi' => 'Whatsapp::Qr::Zapi::Adapter'
  }.freeze
  KEYS = ADAPTERS.keys.freeze

  module_function

  def qr?(provider)
    KEYS.include?(provider.to_s)
  end

  def adapter_class(provider)
    ADAPTERS.fetch(provider.to_s).constantize
  end

  def adapter_for(channel, settings: nil)
    adapter_class(channel.provider).new(channel: channel, settings: settings || Whatsapp::Qr::Settings.for(channel.provider))
  end

  def available?(provider)
    qr?(provider) && Whatsapp::Qr::Settings.for(provider).available?
  end

  # Providers ready for new inboxes (sent to the dashboard as window.chatwootConfig.whatsappQrProviders).
  def available_keys
    KEYS.select { |key| available?(key) }
  end
end
