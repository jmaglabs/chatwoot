# JMAG Labs fork: checks the single WhatsApp Cloud webhook verify token typed in Super Admin.
module WhatsappWebhookTokenCheck
  WHATSAPP_EMBEDDED_CONFIGS = %w[WHATSAPP_APP_ID WHATSAPP_APP_SECRET WHATSAPP_CONFIGURATION_ID WHATSAPP_API_VERSION
                                 WHATSAPP_WEBHOOK_VERIFY_TOKEN].freeze
  WHATSAPP_WEBHOOK_TOKEN_FORMAT = /\A\S{16,200}\z/

  private

  # Meta sends this token back as typed, so a blank one (feature off) or a long one with no spaces.
  def whatsapp_webhook_token_errors
    return [] unless @config == 'whatsapp_embedded'

    token = params.fetch(:app_config, ActionController::Parameters.new)[Channel::Whatsapp::GLOBAL_WEBHOOK_VERIFY_TOKEN_CONFIG].to_s
    return [] if token.empty? || WHATSAPP_WEBHOOK_TOKEN_FORMAT.match?(token)

    [t('super_admin.whatsapp_webhook.errors.invalid_token')]
  end
end
