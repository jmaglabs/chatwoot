# Fictitious PIX "copia e cola" codes (BR Code) with a valid CRC, for specs.
module PaymentRequestSpecHelpers
  def pix_tlv(id, value)
    "#{id}#{format('%02d', value.length)}#{value}"
  end

  def build_pix_code(key: '12345678909', url: nil, name: 'LOJA EXEMPLO')
    account = pix_tlv('00', 'br.gov.bcb.pix') + (url ? pix_tlv('25', url) : pix_tlv('01', key))
    payload = [pix_tlv('00', '01'), pix_tlv('26', account), pix_tlv('52', '0000'), pix_tlv('53', '986'),
               pix_tlv('54', '600.00'), pix_tlv('58', 'BR'), pix_tlv('59', name), pix_tlv('60', 'SAO PAULO'),
               pix_tlv('62', pix_tlv('05', '***')), '6304'].join
    payload + PaymentRequests::PixCode.crc16(payload)
  end

  # Fictitious 47-digit boleto digitable line.
  def fake_boleto_line
    '23793381286000000000300000000400184340000060000'
  end
end

RSpec.configure do |config|
  config.include PaymentRequestSpecHelpers
end
