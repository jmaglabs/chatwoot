# An error answer of the Meta Graph API for a WhatsApp Cloud inbox.
#
# The screen gets a short text in the user's language instead of the raw Meta
# text, which goes to the log only (access tokens filtered out). Error 190
# (token expired or revoked) also marks the inbox as needing a new token, and
# a call that works clears that mark: see WhatsappMetaTokenStatus.
# https://developers.facebook.com/docs/whatsapp/cloud-api/support/error-codes
class Whatsapp::MetaError
  TOKEN_CODE = 190
  TOKEN_SUBCODES = [463, 467].freeze
  PERMISSION_CODES = [3, 10, 131_005].freeze
  PARAMETER_CODES = [100, 131_008, 131_009].freeze
  RATE_LIMIT_CODES = [4, 17, 32, 613, 80_007, 130_429, 131_056].freeze
  TOKEN_PATTERN = /(access_token=)?EAA[A-Za-z0-9]{10,}/

  attr_reader :code, :subcode, :raw_message

  # The "error" object of a Graph API answer (HTTParty response or hash).
  def self.from_response(response)
    parsed = response.respond_to?(:parsed_response) ? response.parsed_response : response
    new(parsed.is_a?(Hash) ? parsed['error'] : nil)
  end

  # Keeps the inbox mark in step with the answer: a working call clears it,
  # a refused token sets it. Returns the error, or nil when the call worked.
  def self.track(channel, response)
    if response.success?
      channel.meta_token_accepted!
      return
    end

    error = from_response(response)
    channel.meta_token_rejected! if error.token_invalid?
    error
  end

  # Text saved on a message Meta refused: our text when the token was refused,
  # the Meta text otherwise (it explains things like the 24-hour window).
  def self.failed_message_text(channel, response)
    error = from_response(response)
    return error.user_message(channel, locale: channel.account&.locale.presence || I18n.default_locale) if error.token_invalid?
    # Calls and call permission requests (JMAG Labs fork): short text in the account language.
    return Whatsapp::VoiceCalls::MetaErrorText.text(error.code, error.raw_message, channel.account) if error.calling?

    response.parsed_response.dig('error', 'message') if response.parsed_response.is_a?(Hash)
  end

  def initialize(error)
    error = error.is_a?(Hash) ? error : {}
    @code = error['code'].presence&.to_i
    @subcode = error['error_subcode'].presence&.to_i
    @raw_message = (error['error_user_msg'].presence || error['message']).to_s
  end

  # Calling errors (138xxx), such as the call permission request limit.
  def calling?
    code.present? && (138_000...139_000).cover?(code) && Whatsapp::VoiceCalls::MetaErrorText.known?(code)
  end

  def token_invalid?
    code == TOKEN_CODE || TOKEN_SUBCODES.include?(subcode)
  end

  def kind
    return :token if token_invalid?
    return :permission if PERMISSION_CODES.include?(code) || (200..299).cover?(code)
    return :parameter if PARAMETER_CODES.include?(code)
    return :rate_limit if RATE_LIMIT_CODES.include?(code)

    :generic
  end

  def user_message(channel, locale: I18n.locale)
    inbox = channel.inbox&.name.presence || channel.phone_number
    I18n.with_locale(locale) do
      next I18n.t("whatsapp_meta_errors.#{token_message_key(channel)}", inbox: inbox) if kind == :token
      next I18n.t('whatsapp_meta_errors.generic_with_code', code: code) if kind == :generic && code

      I18n.t("whatsapp_meta_errors.#{kind}", inbox: inbox)
    end
  end

  # For the log: codes and the Meta text, without access tokens.
  def log_details
    "code=#{code} subcode=#{subcode} meta_message=#{raw_message.gsub(TOKEN_PATTERN, '[FILTERED]').truncate(300)}"
  end

  private

  def token_message_key(channel)
    channel.provider_config.to_h['source'] == 'embedded_signup' ? 'token_expired_embedded' : 'token_expired'
  end
end
