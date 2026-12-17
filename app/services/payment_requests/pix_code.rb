# Reads a PIX "copia e cola" code (BR Code, EMV TLV format) just enough to
# validate it and to find the data Meta asks for in a pix_dynamic_code:
# the receiver name (tag 59) and, for static codes, the PIX key (tag 26.01).
# Dynamic codes carry a URL (tag 26.25) instead of the key.
class PaymentRequests::PixCode
  PIX_GUI = 'br.gov.bcb.pix'.freeze
  MAX_LENGTH = 512
  UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  attr_reader :code

  def initialize(code)
    @code = code.to_s.strip
  end

  def valid?
    return false if code.blank? || code.length > MAX_LENGTH
    return false unless code.start_with?('000201')
    return false unless code.match?(/6304[0-9A-Fa-f]{4}\z/)
    return false unless crc_valid?

    pix_account.present? && merchant_name.present?
  end

  def merchant_name
    fields['59'].to_s.strip.presence
  end

  def key
    pix_account&.dig('01').to_s.strip.presence
  end

  # CPF and CNPJ keys are often typed with dots, dashes and slashes.
  def self.normalize_key(key)
    value = key.to_s.strip
    value.match?(%r{\A[\d.\-/ ]+\z}) ? value.delete('^0-9') : value
  end

  def self.key_type_for(key)
    value = key.to_s.strip
    return 'EMAIL' if value.include?('@')
    return 'PHONE' if value.match?(/\A\+\d{10,15}\z/)
    return 'EVP' if value.match?(UUID)

    digits = value.delete('^0-9')
    return nil unless digits == value

    { 11 => 'CPF', 14 => 'CNPJ' }[digits.length]
  end

  # CRC16/CCITT-FALSE over the whole code up to and including "6304".
  def self.crc16(payload)
    crc = 0xFFFF
    payload.each_byte do |byte|
      crc ^= byte << 8
      8.times { crc = crc.anybits?(0x8000) ? ((crc << 1) ^ 0x1021) & 0xFFFF : (crc << 1) & 0xFFFF }
    end
    format('%04X', crc)
  end

  private

  def crc_valid?
    self.class.crc16(code[0...-4]) == code[-4..].upcase
  end

  def fields
    @fields ||= parse(code) || {}
  end

  # Merchant account information templates are tags 26 to 51; PIX is the one
  # whose GUI (sub tag 00) is br.gov.bcb.pix.
  def pix_account
    return @pix_account if defined?(@pix_account)

    @pix_account = (26..51).lazy.filter_map do |tag|
      sub = parse(fields[tag.to_s])
      sub if sub && sub['00'].to_s.casecmp?(PIX_GUI)
    end.first
  end

  def parse(text)
    return nil if text.blank?

    result = {}
    rest = text
    until rest.empty?
      match = rest.match(/\A(\d{2})(\d{2})/)
      return nil unless match

      length = match[2].to_i
      return nil if rest.length < 4 + length

      result[match[1]] = rest[4, length]
      rest = rest[(4 + length)..]
    end
    result
  end
end
