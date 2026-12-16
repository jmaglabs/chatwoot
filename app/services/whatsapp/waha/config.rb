# Installation wide settings of the WAHA (WhatsApp HTTP API) provider, kept in the Super Admin
# (Settings > WhatsApp > WAHA). Inboxes never store the server URL or the API key: every call reads
# them from here, so rotating the key in the Super Admin applies to all WAHA inboxes at once.
class Whatsapp::Waha::Config
  KEYS = %w[WAHA_ENABLED WAHA_API_URL WAHA_API_KEY].freeze

  class << self
    def enabled?
      ActiveModel::Type::Boolean.new.cast(GlobalConfigService.load('WAHA_ENABLED', false)) == true
    end

    def api_url
      GlobalConfigService.load('WAHA_API_URL', nil).to_s.strip.delete_suffix('/').presence
    end

    def api_key
      GlobalConfigService.load('WAHA_API_KEY', nil).to_s.strip.presence
    end

    # True when agents may create WAHA inboxes and existing ones may talk to the server.
    def available?
      enabled? && api_url.present? && api_key.present?
    end
  end
end
