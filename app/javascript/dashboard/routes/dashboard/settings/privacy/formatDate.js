// Dates of the Privacidade (LGPD) page in the language of the account.
const intlLocale = locale => String(locale || 'en').replace('_', '-');

// '2026-12-20' (a day, no time zone) or a Unix time in seconds.
export const formatDay = (value, locale) => {
  if (!value) return '';
  const date =
    typeof value === 'number'
      ? new Date(value * 1000)
      : new Date(`${value}T12:00:00`);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(intlLocale(locale), {
    dateStyle: 'short',
  }).format(date);
};

export const formatDateTime = (value, locale) => {
  if (!value) return '';
  const date = new Date(value * 1000);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(intlLocale(locale), {
    dateStyle: 'short',
    timeStyle: 'short',
  }).format(date);
};

// Today in the browser, as '2026-12-20'.
export const today = () => {
  const now = new Date();
  const pad = number => String(number).padStart(2, '0');
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
};
