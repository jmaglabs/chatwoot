// The "wait for silence" step of a macro. Its params are the amount and the unit,
// both as text (['2', 'hours']); the server checks the same limits.
const SILENCE_ACTION = 'wait_for_silence';

export const MINUTES_PER_UNIT = { minutes: 1, hours: 60, days: 24 * 60 };
export const MAX_SILENCE_MINUTES = 90 * MINUTES_PER_UNIT.days;

export const isSilenceStep = action => action?.action_name === SILENCE_ACTION;

export const silenceStepOf = macro => macro.actions?.find(isSilenceStep);

/** @returns {number|null} The time in minutes, or null while it is not a number. */
export const silenceMinutes = ([amount, unit] = []) =>
  /^\d+$/.test(String(amount ?? '')) && MINUTES_PER_UNIT[unit]
    ? Number(amount) * MINUTES_PER_UNIT[unit]
    : null;

export const isValidSilence = params => {
  const minutes = silenceMinutes(params);
  return minutes !== null && minutes >= 1 && minutes <= MAX_SILENCE_MINUTES;
};

/** "2 hours", with the `formatUnit` of useNumberFormatter. */
export const formatSilence = ([amount, unit], formatUnit) =>
  formatUnit(Number(amount), unit.slice(0, -1));
