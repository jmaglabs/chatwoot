// Money helpers for the CRM AI settings. The API speaks cents (BRL).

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

export const formatCents = (cents, locale, { maxDigits = 2 } = {}) =>
  new Intl.NumberFormat(localeTag(locale), {
    style: 'currency',
    currency: 'BRL',
    minimumFractionDigits: 2,
    maximumFractionDigits: maxDigits,
  }).format(Number(cents || 0) / 100);

// Progress bar colour: amber from the alert threshold, red at 100%.
export const usageLevel = (percent, threshold) => {
  if (percent === null || percent === undefined) return 'none';
  if (percent >= 100) return 'over';
  if (percent >= threshold) return 'alert';
  return 'ok';
};
