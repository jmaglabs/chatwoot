# The secret of a CrmAiTool (Bearer token or API key): encrypted, shown only by its
# last characters, sent only to the server it was given for, and how it travels.
module CrmAiToolSecret
  extend ActiveSupport::Concern

  # The authentication of every request: "Authorization: Bearer ..." or the header of the tool.
  def auth_headers
    case auth_type
    when 'bearer' then { 'Authorization' => "Bearer #{secret}" }
    when 'header' then { auth_header_name => secret.to_s }
    else {}
    end
  end

  # Headers that must not follow a redirect to another server.
  def sensitive_headers
    auth_type == 'header' ? [auth_header_name] : []
  end

  def secret_present?
    secret.present?
  end

  private

  def stamp_secret
    return unless secret_changed?

    self.secret_hint = secret&.last(self.class::HINT_LENGTH)
  end

  def secret_valid
    return errors.add(:secret, self.class.error_text(:secret_blank)) if secret.blank?
    return errors.add(:secret, self.class.error_text(:secret_invalid)) if secret.length > self.class::MAX_SECRET || secret.match?(/[\r\n]/)
    # A saved secret only goes to the server it was given for.
    return unless persisted? && !secret_changed? && server_changed?

    errors.add(:secret, self.class.error_text(:secret_again))
  end

  def server_changed?
    return false unless url_changed? && url_was.present?

    origin(url_was) != origin(url)
  end

  def origin(value)
    uri = URI.parse(value.to_s.gsub(self.class::PLACEHOLDER, 'x'))
    [uri.scheme, uri.host&.downcase, uri.port]
  rescue URI::InvalidURIError
    nil
  end

  def secret_needs_encryption
    return if CrmAiSetting.encryption_available? || !secret_changed? || secret.blank?

    errors.add(:secret, self.class.error_text(:encryption_unavailable))
  end
end
