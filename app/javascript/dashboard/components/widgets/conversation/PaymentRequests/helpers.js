// Checks of the "Solicitar pagamento" (manual) form. The backend repeats them
// (PaymentRequests::SendService); here they only give early feedback in pt-BR.

export const DESCRIPTION_MAX = 300;
const MAX_AMOUNT_CENTS = 9999999999;
const BOLETO_FORMAT = /^\d{47,48}$/;
const KEY_UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// "1.234,56", "1234,5", "1234.56" or "600" -> cents (integer), or null.
export const parseAmountToCents = value => {
  const text = String(value ?? '')
    .replace(/\s|R\$/g, '')
    .trim();
  if (!text) return null;
  let normalized = text;
  if (text.includes(',')) {
    normalized = text.replace(/\./g, '').replace(',', '.');
  } else if (/^\d{1,3}(\.\d{3})+$/.test(text)) {
    normalized = text.replace(/\./g, '');
  }
  if (!/^\d+(\.\d{1,2})?$/.test(normalized)) return null;
  const [reais, centavos = ''] = normalized.split('.');
  return Number(reais) * 100 + Number(centavos.padEnd(2, '0'));
};

export const formatCents = cents =>
  new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' })
    .format((Number(cents) || 0) / 100)
    .replace(/\u00a0/g, ' ');

// "2026-12-20" -> "20/12/2026"
export const formatIsoDate = iso => {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso || '');
  return match ? `${match[3]}/${match[2]}/${match[1]}` : '';
};

export const todayInBrasilia = (now = new Date()) =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Sao_Paulo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(now);

export const normalizeBoleto = value =>
  String(value || '').replace(/[\s.-]/g, '');

export const normalizePixCode = value =>
  String(value || '')
    .replace(/[\r\n]/g, '')
    .trim();

export const normalizePixKey = value => {
  const text = String(value || '').trim();
  return /^[\d./\- ]+$/.test(text) ? text.replace(/\D/g, '') : text;
};

export const pixKeyType = key => {
  const value = String(key || '').trim();
  if (!value) return null;
  if (value.includes('@')) return 'EMAIL';
  if (/^\+\d{10,15}$/.test(value)) return 'PHONE';
  if (KEY_UUID.test(value)) return 'EVP';
  if (/^\d{11}$/.test(value)) return 'CPF';
  if (/^\d{14}$/.test(value)) return 'CNPJ';
  return null;
};

export const crc16 = payload => {
  let crc = 0xffff;
  for (let i = 0; i < payload.length; i += 1) {
    // eslint-disable-next-line no-bitwise
    crc ^= payload.charCodeAt(i) << 8;
    for (let bit = 0; bit < 8; bit += 1) {
      // eslint-disable-next-line no-bitwise
      crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff;
    }
  }
  return crc.toString(16).toUpperCase().padStart(4, '0');
};

const parseTlv = text => {
  const fields = {};
  let rest = text;
  while (rest.length) {
    const match = /^(\d{2})(\d{2})/.exec(rest);
    if (!match) return null;
    const length = Number(match[2]);
    if (rest.length < 4 + length) return null;
    fields[match[1]] = rest.slice(4, 4 + length);
    rest = rest.slice(4 + length);
  }
  return fields;
};

// Basic read of a PIX "copia e cola" (BR Code): format, CRC, receiver and key.
export const parsePixCode = value => {
  const code = normalizePixCode(value);
  const invalid = { valid: false, key: null, merchantName: null };
  if (!code || code.length > 512 || !code.startsWith('000201')) return invalid;
  if (!/6304[0-9A-Fa-f]{4}$/.test(code)) return invalid;
  if (crc16(code.slice(0, -4)) !== code.slice(-4).toUpperCase()) return invalid;
  const fields = parseTlv(code);
  if (!fields) return invalid;
  let account = null;
  for (let tag = 26; tag <= 51 && !account; tag += 1) {
    const sub = fields[String(tag)] && parseTlv(fields[String(tag)]);
    if (sub && String(sub['00']).toLowerCase() === 'br.gov.bcb.pix') {
      account = sub;
    }
  }
  const merchantName = (fields['59'] || '').trim() || null;
  if (!account || !merchantName) return invalid;
  return {
    valid: true,
    key: (account['01'] || '').trim() || null,
    merchantName,
  };
};

export const isHttpsLink = value => {
  const text = String(value || '').trim();
  if (!text || /\s/.test(text) || text.length > 2000) return false;
  try {
    const url = new URL(text);
    return url.protocol === 'https:' && !!url.hostname;
  } catch {
    return false;
  }
};

// Errors keyed by field. Values are i18n keys under PAYMENT_REQUEST.ERRORS.
export const paymentFormErrors = (form, { isCloud = false, today } = {}) => {
  const errors = {};
  const cents = parseAmountToCents(form.amount);
  if (cents === null || cents <= 0) errors.amount = 'AMOUNT_INVALID';
  else if (cents > MAX_AMOUNT_CENTS) errors.amount = 'AMOUNT_TOO_HIGH';

  const description = String(form.description || '').trim();
  if (!description) errors.description = 'DESCRIPTION_REQUIRED';
  else if (description.length > DESCRIPTION_MAX)
    errors.description = 'DESCRIPTION_TOO_LONG';

  if (form.dueDate && form.dueDate < (today || todayInBrasilia()))
    errors.dueDate = 'DUE_DATE_PAST';

  const pixCode = normalizePixCode(form.pixCode);
  const boleto = normalizeBoleto(form.boletoLine);
  const link = String(form.paymentLink || '').trim();
  if (!pixCode && !boleto && !link) errors.methods = 'METHOD_REQUIRED';

  if (pixCode) {
    const pix = parsePixCode(pixCode);
    const key = normalizePixKey(form.pixKey) || pix.key;
    if (!pix.valid) errors.pixCode = 'PIX_INVALID';
    else if (isCloud && !key) errors.pixKey = 'PIX_KEY_REQUIRED';
    else if (isCloud && !pixKeyType(key)) errors.pixKey = 'PIX_KEY_INVALID';
  }
  if (boleto && !BOLETO_FORMAT.test(boleto))
    errors.boletoLine = 'BOLETO_INVALID';
  if (link && !isHttpsLink(link)) errors.paymentLink = 'LINK_INVALID';
  return errors;
};

export const buildPaymentPayload = form => {
  const payload = {
    amount_cents: parseAmountToCents(form.amount),
    description: String(form.description || '').trim(),
    due_date: form.dueDate || undefined,
    pix_code: normalizePixCode(form.pixCode) || undefined,
    pix_key: normalizePixKey(form.pixKey) || undefined,
    boleto_line: normalizeBoleto(form.boletoLine) || undefined,
    payment_link: String(form.paymentLink || '').trim() || undefined,
  };
  return Object.fromEntries(
    Object.entries(payload).filter(([, value]) => value !== undefined)
  );
};
