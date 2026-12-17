// Dates in reports follow the interface language (pt_BR shows "10/12/2026", not "Dec 10, 2026").
export const toIntlLocale = locale => {
  const normalized = (locale || 'en').replace(/_/g, '-');
  if (Intl.DateTimeFormat.supportedLocalesOf([normalized]).length) {
    return normalized;
  }
  const base = normalized.split('-')[0];
  return Intl.DateTimeFormat.supportedLocalesOf([base]).length ? base : 'en';
};

export const REPORT_DATE_FORMATS = {
  // 10/12/2026
  shortDate: { day: '2-digit', month: '2-digit', year: 'numeric' },
  // 10/12/2026 13:00
  shortDateTime: {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  },
  // 10 de dez. de 2026 13:00
  mediumDateTime: { dateStyle: 'medium', timeStyle: 'short' },
  // 10 de dez.
  dayMonth: { day: '2-digit', month: 'short' },
  // 10/12: short enough for chart axis labels on a phone
  dayMonthNumeric: { day: '2-digit', month: '2-digit' },
  // dez. de 2026
  monthYear: { month: 'short', year: 'numeric' },
  // 2026
  year: { year: 'numeric' },
};

export const formatReportDate = (date, locale, formatName = 'shortDate') =>
  new Intl.DateTimeFormat(
    toIntlLocale(locale),
    REPORT_DATE_FORMATS[formatName]
  ).format(date);
