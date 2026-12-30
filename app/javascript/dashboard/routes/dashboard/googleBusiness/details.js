// The form of the page "Perfil": what Google has, what the person changed.
export const DAYS = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];
export const OPEN = 'open';
export const CLOSED_TEMPORARILY = 'closed_temporarily';
export const CLOSED_PERMANENTLY = 'closed_permanently';
// One main number and two others.
export const PHONES = 3;
export const DESCRIPTION_LIMIT = 750;
export const DEFAULT_HOURS = { opens: '09:00', closes: '18:00' };

const MIDNIGHT = '00:00';

// From the first field of the page to the last one.
export const FIELDS = [
  'title',
  'phones',
  'website',
  'description',
  'status',
  'hours',
  'special_hours',
];

const inOrder = (rows, orderOf) =>
  [...rows].sort((a, b) => orderOf(a).localeCompare(orderOf(b)));

// The same thing written always in the same way.
const CLEAN = {
  phones: phones => phones.map(phone => phone.trim()).filter(Boolean),
  hours: rows =>
    inOrder(
      rows.map(({ day, opens, closes }) => ({ day, opens, closes })),
      row => `${DAYS.indexOf(row.day)}${row.opens}`
    ),
  special_hours: rows =>
    inOrder(
      rows.map(({ date, closed, opens, closes }) =>
        closed
          ? { date, closed, opens: null, closes: null }
          : { date, closed, opens, closes }
      ),
      row => `${row.date}${row.opens || ''}`
    ),
};
const clean = (field, value) =>
  CLEAN[field] ? CLEAN[field](value) : value.trim();

export const formOf = details => ({
  title: details.title,
  phones: Array.from(
    { length: Math.max(PHONES, details.phones.length) },
    (_, index) => details.phones[index] || ''
  ),
  website: details.website,
  description: details.description,
  status: details.status,
  hours: details.hours.map(row => ({ ...row })),
  special_hours: details.special_hours.map(row => ({ ...row })),
});

// Only what changed, the way the API takes it.
export const changesOf = (details, form) =>
  Object.fromEntries(
    FIELDS.map(field => [field, clean(field, form[field])]).filter(
      ([field, value]) =>
        JSON.stringify(value) !== JSON.stringify(clean(field, details[field]))
    )
  );

export const isWholeDay = ({ opens, closes }) =>
  opens === MIDNIGHT && closes === MIDNIGHT;
export const endsNextDay = ({ opens, closes }) =>
  closes !== MIDNIGHT && closes < opens;
