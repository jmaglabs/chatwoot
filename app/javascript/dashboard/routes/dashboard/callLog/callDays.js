// The calls of the phone list, in days: "Hoje", "Ontem", "19 de dez.". The day is the
// one of the person's clock, as the time shown beside each call.
const dayKey = date =>
  `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()}`;

// Consecutive calls of the same day, in the order they came.
export const groupCallsByDay = calls =>
  calls.reduce((days, call) => {
    const date = new Date(call.created_at * 1000);
    const key = dayKey(date);
    const last = days[days.length - 1];
    if (last?.key === key) last.calls.push(call);
    else days.push({ key, date, calls: [call] });
    return days;
  }, []);

// 'TODAY', 'YESTERDAY' or null for the other days.
export const relativeDay = (date, now = new Date()) => {
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (dayKey(date) === dayKey(now)) return 'TODAY';
  if (dayKey(date) === dayKey(yesterday)) return 'YESTERDAY';
  return null;
};
