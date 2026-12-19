const PROVIDER_NAMES = {
  openai: 'OpenAI',
  anthropic: 'Anthropic',
  gemini: 'Gemini',
};

export const providerName = id => PROVIDER_NAMES[id] || id || '';

// Money helpers. The funnels and goals screens use the ones in reais; the cost and
// the limit of the AI are in US dollars (formatUsd, parseUsdToCents). The API speaks cents.

// "150", "150,5", "1.234,56" or "1234.56" -> cents. Empty -> null; invalid -> NaN.
export const parseMoneyToCents = value => {
  const text = String(value ?? '')
    .replace(/\s|R\$/g, '')
    .trim();
  if (!text) return null;

  let normalized = text;
  if (text.includes(',')) {
    normalized = text.replace(/\./g, '').replace(',', '.');
  } else if ((text.match(/\./g) || []).length > 1) {
    normalized = text.replace(/\./g, '');
  }
  if (!/^\d+(\.\d{1,2})?$/.test(normalized)) return NaN;
  return Math.round(Number(normalized) * 100);
};

const decimalSeparator = locale => {
  const part = new Intl.NumberFormat(locale)
    .formatToParts(1.1)
    .find(item => item.type === 'decimal');
  return part ? part.value : '.';
};

export const localeTag = locale => String(locale || 'en').replace('_', '-');

// cents -> "150,00" (pt-BR) / "150.00" (en) for the budget input.
export const centsToInput = (cents, locale) => {
  if (cents === null || cents === undefined || cents === '') return '';
  return (Number(cents) / 100)
    .toFixed(2)
    .replace('.', decimalSeparator(localeTag(locale)));
};

export const formatCents = (cents, locale) =>
  new Intl.NumberFormat(localeTag(locale), {
    style: 'currency',
    currency: 'BRL',
  }).format(Number(cents || 0) / 100);

// "US$ 25" or "$25.00" -> 2500. An amount in reais is invalid here (NaN).
export const parseUsdToCents = value => {
  const text = String(value ?? '');
  if (/R\$/i.test(text)) return NaN;
  return parseMoneyToCents(text.replace(/US\$|\$/gi, ''));
};

// 1.59 cents -> "US$ 0,0159" (pt-BR). AI calls cost fractions of a cent, so amounts
// below one dollar show up to 4 decimals.
export const formatUsd = (cents, locale) => {
  const amount = Number(cents || 0) / 100;
  return new Intl.NumberFormat(localeTag(locale), {
    style: 'currency',
    currency: 'USD',
    minimumFractionDigits: 2,
    maximumFractionDigits: amount < 1 ? 4 : 2,
  }).format(amount);
};

// Progress bar colour: amber from the alert threshold, red at 100%.
export const usageLevel = (percent, threshold) => {
  if (percent === null || percent === undefined) return 'none';
  if (percent >= 100) return 'over';
  if (percent >= threshold) return 'alert';
  return 'ok';
};

// Label of an AI error code (usage rows and the connection test). Literal keys
// (no dynamic i18n keys); unknown codes show as they come.
export const aiErrorLabel = (t, code) => {
  if (!code) return '';
  const labels = {
    rate_limited: () => t('CRM_AI.USAGE.ERROR_CODE.RATE_LIMITED'),
    unauthorized: () => t('CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED'),
    payment_required: () => t('CRM_AI.USAGE.ERROR_CODE.PAYMENT_REQUIRED'),
    context_too_long: () => t('CRM_AI.USAGE.ERROR_CODE.CONTEXT_TOO_LONG'),
    content_filtered: () => t('CRM_AI.USAGE.ERROR_CODE.CONTENT_FILTERED'),
    provider_unavailable: () =>
      t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_UNAVAILABLE'),
    bad_request: () => t('CRM_AI.USAGE.ERROR_CODE.BAD_REQUEST'),
    model_not_found: () => t('CRM_AI.USAGE.ERROR_CODE.MODEL_NOT_FOUND'),
    configuration: () => t('CRM_AI.USAGE.ERROR_CODE.CONFIGURATION'),
    timeout: () => t('CRM_AI.USAGE.ERROR_CODE.TIMEOUT'),
    connection_failed: () => t('CRM_AI.USAGE.ERROR_CODE.CONNECTION_FAILED'),
    provider_error: () => t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_ERROR'),
    empty_reply: () => t('CRM_AI.USAGE.ERROR_CODE.EMPTY_REPLY'),
    internal: () => t('CRM_AI.USAGE.ERROR_CODE.INTERNAL'),
    provider_missing: () => t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_MISSING'),
    disabled: () => t('CRM_AI.USAGE.ERROR_CODE.DISABLED'),
    endpoint_blocked: () => t('CRM_AI.USAGE.ERROR_CODE.ENDPOINT_BLOCKED'),
    no_budget: () => t('CRM_AI.USAGE.ERROR_CODE.NO_BUDGET'),
    over_budget: () => t('CRM_AI.USAGE.ERROR_CODE.OVER_BUDGET'),
  };
  return labels[code]?.() || t('CRM_AI.USAGE.ERROR_CODE.OTHER', { code });
};
