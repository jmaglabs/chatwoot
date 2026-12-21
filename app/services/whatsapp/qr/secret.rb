# Encrypts the keys of the QR providers (Super Admin key, instance tokens) with Active Record
# Encryption. Nothing is stored in clear: without the ACTIVE_RECORD_ENCRYPTION_* keys a key cannot be saved.
module Whatsapp::Qr::Secret
  # A Client::Error, so every caller that handles provider failures also handles an unreadable key.
  class UnreadableError < Whatsapp::Qr::Client::Error; end

  HINT_LENGTH = 4

  module_function

  # Kept apart so specs can stub it without touching Chatwoot.encryption_configured?.
  def available?
    Chatwoot.encryption_configured?
  end

  def encrypt(value)
    return if value.blank?

    ActiveRecord::Encryption.encryptor.encrypt(value.to_s)
  end

  def decrypt(value)
    return if value.blank?

    ActiveRecord::Encryption.encryptor.decrypt(value.to_s)
  rescue ActiveRecord::Encryption::Errors::Base
    raise UnreadableError, 'The saved key cannot be read. Type it again.'
  end

  # Last characters shown on the screens; short keys show nothing.
  def hint(value)
    value = value.to_s
    value.length > 8 ? value.last(HINT_LENGTH) : nil
  end
end
