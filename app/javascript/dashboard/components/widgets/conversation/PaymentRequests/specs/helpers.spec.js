import {
  buildPaymentPayload,
  crc16,
  formatCents,
  formatIsoDate,
  isHttpsLink,
  normalizePixKey,
  parseAmountToCents,
  parsePixCode,
  paymentFormErrors,
  pixKeyType,
  todayInBrasilia,
} from '../helpers';
import { FAKE_BOLETO, buildPixCode } from './pixFixture';

const STATIC_PIX = buildPixCode({ key: 'pagamentos@exemplo.com' });
const DYNAMIC_PIX = buildPixCode({ url: 'pix.exemplo.com/qr/v2/abc123' });
const TODAY = '2026-12-17';

const validForm = (overrides = {}) => ({
  amount: '600,00',
  description: 'Mensalidade de julho',
  dueDate: '',
  pixCode: '',
  pixKey: '',
  boletoLine: '',
  paymentLink: 'https://pagar.exemplo.com/abc',
  ...overrides,
});

describe('PaymentRequests helpers', () => {
  it('parses amounts typed in Brazilian format', () => {
    expect(parseAmountToCents('600')).toBe(60000);
    expect(parseAmountToCents('1.234,56')).toBe(123456);
    expect(parseAmountToCents('1234,5')).toBe(123450);
    expect(parseAmountToCents('1.234')).toBe(123400);
    expect(parseAmountToCents('R$ 10,99')).toBe(1099);
    expect(parseAmountToCents('abc')).toBeNull();
    expect(parseAmountToCents('1,234')).toBeNull();
    expect(parseAmountToCents('')).toBeNull();
  });

  it('formats money and dates in pt-BR', () => {
    expect(formatCents(123456)).toBe('R$ 1.234,56');
    expect(formatIsoDate('2026-12-20')).toBe('20/12/2026');
    expect(formatIsoDate('x')).toBe('');
    expect(todayInBrasilia(new Date('2026-12-18T01:00:00Z'))).toBe(
      '2026-12-17'
    );
  });

  it('computes the BR Code CRC16', () => {
    expect(crc16('123456789')).toBe('29B1');
  });

  it('reads static and dynamic PIX codes and rejects broken ones', () => {
    expect(parsePixCode(STATIC_PIX)).toEqual({
      valid: true,
      key: 'pagamentos@exemplo.com',
      merchantName: 'LOJA EXEMPLO',
    });
    expect(parsePixCode(DYNAMIC_PIX)).toMatchObject({ valid: true, key: null });
    expect(parsePixCode(`${STATIC_PIX.slice(0, -4)}0000`).valid).toBe(false);
    expect(parsePixCode(STATIC_PIX.slice(0, 40)).valid).toBe(false);
    expect(parsePixCode('não é pix').valid).toBe(false);
  });

  it('detects PIX key types', () => {
    expect(pixKeyType('a@b.com')).toBe('EMAIL');
    expect(pixKeyType('+5511999990000')).toBe('PHONE');
    expect(pixKeyType('123e4567-e89b-12d3-a456-426614174000')).toBe('EVP');
    expect(pixKeyType(normalizePixKey('123.456.789-09'))).toBe('CPF');
    expect(pixKeyType(normalizePixKey('12.345.678/0001-95'))).toBe('CNPJ');
    expect(pixKeyType('chave')).toBeNull();
  });

  it('accepts only https links', () => {
    expect(isHttpsLink('https://pagar.exemplo.com/x')).toBe(true);
    expect(isHttpsLink('http://pagar.exemplo.com/x')).toBe(false);
    expect(isHttpsLink(['javascript', 'alert(1)'].join(':'))).toBe(false);
    expect(isHttpsLink('https://exemplo.com/a b')).toBe(false);
  });

  it('accepts a valid form', () => {
    expect(paymentFormErrors(validForm(), { today: TODAY })).toEqual({});
  });

  it('flags each invalid field', () => {
    const errors = paymentFormErrors(
      validForm({
        amount: '0',
        description: '  ',
        dueDate: '2026-12-16',
        pixCode: '00020126abc',
        boletoLine: '1234',
        paymentLink: 'http://pagar.exemplo.com',
      }),
      { today: TODAY }
    );
    expect(errors).toEqual({
      amount: 'AMOUNT_INVALID',
      description: 'DESCRIPTION_REQUIRED',
      dueDate: 'DUE_DATE_PAST',
      pixCode: 'PIX_INVALID',
      boletoLine: 'BOLETO_INVALID',
      paymentLink: 'LINK_INVALID',
    });
  });

  it('requires at least one payment method', () => {
    expect(
      paymentFormErrors(validForm({ paymentLink: '' }), { today: TODAY })
    ).toEqual({ methods: 'METHOD_REQUIRED' });
  });

  it('asks for the PIX key of dynamic codes only on WhatsApp Cloud', () => {
    const form = validForm({ paymentLink: '', pixCode: DYNAMIC_PIX });
    expect(paymentFormErrors(form, { today: TODAY })).toEqual({});
    expect(paymentFormErrors(form, { today: TODAY, isCloud: true })).toEqual({
      pixKey: 'PIX_KEY_REQUIRED',
    });
    expect(
      paymentFormErrors(
        { ...form, pixKey: '12.345.678/0001-95' },
        { today: TODAY, isCloud: true }
      )
    ).toEqual({});
    expect(
      paymentFormErrors(validForm({ paymentLink: '', pixCode: STATIC_PIX }), {
        today: TODAY,
        isCloud: true,
      })
    ).toEqual({});
  });

  it('builds the API payload', () => {
    expect(
      buildPaymentPayload(
        validForm({
          amount: '1.234,56',
          description: ' Mensalidade ',
          dueDate: '2026-12-20',
          boletoLine: '23793.38128 60000.000003 00000.000400 1 84340000060000',
          pixCode: `${STATIC_PIX}\n`,
        })
      )
    ).toEqual({
      amount_cents: 123456,
      description: 'Mensalidade',
      due_date: '2026-12-20',
      pix_code: STATIC_PIX,
      boleto_line: FAKE_BOLETO,
      payment_link: 'https://pagar.exemplo.com/abc',
    });
  });
});
