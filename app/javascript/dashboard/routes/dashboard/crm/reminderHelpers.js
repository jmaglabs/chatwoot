const pad = value => String(value).padStart(2, '0');

export function addHours(date, hours) {
  return new Date(date.getTime() + hours * 60 * 60 * 1000);
}

export function atNine(date, daysFromNow = 0) {
  const result = new Date(date);
  result.setDate(result.getDate() + daysFromNow);
  result.setHours(9, 0, 0, 0);
  return result;
}

export function tomorrowAtNine(date) {
  return atNine(date, 1);
}

export function nextMondayAtNine(date) {
  const day = date.getDay();
  let daysUntilMonday = (1 - day + 7) % 7;
  if (daysUntilMonday === 0) daysUntilMonday = 7;
  return atNine(date, daysUntilMonday);
}

export function quickRemindAt(kind, now = new Date()) {
  if (kind === 'tomorrow') return tomorrowAtNine(now);
  if (kind === 'monday') return nextMondayAtNine(now);
  return addHours(now, 1);
}

export function toLocalInput(date) {
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) return '';
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export function fromLocalInput(value) {
  if (!value) return null;
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return null;
  return date.toISOString();
}

export function groupReminders(reminders, now = new Date()) {
  const groups = {
    overdue: [],
    today: [],
    upcoming: [],
  };
  const isSameDay = date =>
    date.getFullYear() === now.getFullYear() &&
    date.getMonth() === now.getMonth() &&
    date.getDate() === now.getDate();

  reminders.forEach(reminder => {
    const remindAt = new Date(reminder.remind_at);
    if (reminder.status === 'notified' || remindAt <= now) {
      groups.overdue.push(reminder);
    } else if (isSameDay(remindAt)) {
      groups.today.push(reminder);
    } else {
      groups.upcoming.push(reminder);
    }
  });

  return ['overdue', 'today', 'upcoming']
    .map(key => ({ key, items: groups[key] }))
    .filter(group => group.items.length > 0);
}

export function reminderStatusKey(status) {
  if (status === 'scheduled') return 'SCHEDULED';
  if (status === 'notified') return 'OVERDUE';
  if (status === 'done') return 'DONE';
  return 'CANCELLED';
}

export function reminderStatusClass(status) {
  if (status === 'notified') return 'bg-n-amber-3 text-n-amber-11';
  if (status === 'done') return 'bg-n-teal-3 text-n-teal-11';
  return 'bg-n-alpha-2 text-n-slate-11';
}

export function cancelReasonKey(reason) {
  if (reason === 'customer_replied') return 'REASON_CUSTOMER_REPLIED';
  if (reason === 'no_access') return 'REASON_NO_ACCESS';
  return null;
}
