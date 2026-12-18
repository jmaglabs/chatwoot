// Helpers of CRM > Metas. Months travel as "YYYY-MM"; values as cents (BRL).
export {
  centsToInput,
  formatCents,
  localeTag,
  parseMoneyToCents,
} from '../../settings/crmAi/helpers';

export const METRICS = ['won_count', 'won_value'];

const pad = value => String(value).padStart(2, '0');

export const monthOf = (date = new Date()) =>
  `${date.getFullYear()}-${pad(date.getMonth() + 1)}`;

export const isMonth = value => /^\d{4}-(0[1-9]|1[0-2])$/.test(value || '');

// "2026-12" + 1 -> "2027-01".
export const shiftMonth = (month, delta) => {
  const [year, number] = month.split('-').map(Number);
  return monthOf(new Date(year, number - 1 + delta, 1));
};

// "2026-12" -> "dezembro de 2026".
export const monthLabel = (month, locale) => {
  const [year, number] = month.split('-').map(Number);
  return new Intl.DateTimeFormat(String(locale || 'en').replace('_', '-'), {
    month: 'long',
    year: 'numeric',
  }).format(new Date(year, number - 1, 1));
};

// Width of a progress bar: 0 to 100, even above the goal.
export const barWidth = percent =>
  Math.max(0, Math.min(100, Number(percent) || 0));

// Bar colour: green once the goal is reached.
export const progressLevel = percent => {
  if (percent === null || percent === undefined) return 'none';
  return percent >= 100 ? 'done' : 'ongoing';
};

// "12" -> 12; anything not a whole number above zero -> NaN.
export const parseCount = value => {
  const text = String(value ?? '').trim();
  if (!/^\d+$/.test(text)) return NaN;
  const number = Number(text);
  return number > 0 ? number : NaN;
};
