// Average times in reports, short and in the interface language:
// 45 s, 12 min, 2 h 5 min, 3 d 4 h. Without a value it shows a dash.

export const formatReportDuration = (seconds, t) => {
  const value = Number(seconds);
  if (seconds === null || seconds === undefined || !Number.isFinite(value)) {
    return t('REPORT_SECTIONS.DURATION.EMPTY');
  }
  const total = Math.max(0, Math.round(value));
  if (total < 60) return t('REPORT_SECTIONS.DURATION.SECONDS', { s: total });

  const minutes = Math.floor(total / 60);
  if (minutes < 60)
    return t('REPORT_SECTIONS.DURATION.MINUTES', { m: minutes });

  const hours = Math.floor(minutes / 60);
  if (hours < 24) {
    const m = minutes % 60;
    return m
      ? t('REPORT_SECTIONS.DURATION.HOURS_MINUTES', { h: hours, m })
      : t('REPORT_SECTIONS.DURATION.HOURS', { h: hours });
  }

  const days = Math.floor(hours / 24);
  const h = hours % 24;
  return h
    ? t('REPORT_SECTIONS.DURATION.DAYS_HOURS', { d: days, h })
    : t('REPORT_SECTIONS.DURATION.DAYS', { d: days });
};

// Seconds since an ISO date (for "waiting for 3 h"), never negative.
export const secondsSince = (iso, now = Date.now()) => {
  if (!iso) return null;
  const time = new Date(iso).getTime();
  return Number.isFinite(time) ? Math.max(0, (now - time) / 1000) : null;
};
