import { crc16 } from '../helpers';

const tlv = (tag, value) =>
  `${tag}${String(value.length).padStart(2, '0')}${value}`;

// Valid (fictitious) PIX "copia e cola" for tests. Static codes carry the key,
// dynamic ones only a URL.
export const buildPixCode = ({ key, url, name = 'LOJA EXEMPLO' } = {}) => {
  const account = tlv(
    '26',
    tlv('00', 'br.gov.bcb.pix') + (key ? tlv('01', key) : tlv('25', url))
  );
  const body = [
    tlv('00', '01'),
    account,
    tlv('52', '0000'),
    tlv('53', '986'),
    tlv('58', 'BR'),
    tlv('59', name),
    tlv('60', 'SAO PAULO'),
    tlv('62', tlv('05', '***')),
    '6304',
  ].join('');
  return body + crc16(body);
};

export const FAKE_BOLETO = '23793381286000000000300000000400184340000060000';
