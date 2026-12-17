export const formatFlowResponseLabel = key =>
  key
    .replace(/([a-z\d])([A-Z])/g, '$1 $2')
    .replace(/[_-]+/g, ' ')
    .replace(/\b\w/g, character => character.toUpperCase());

const isPlainObject = value =>
  !!value && typeof value === 'object' && !Array.isArray(value);

const isPrimitive = value =>
  ['string', 'number', 'boolean'].includes(typeof value);

// Turns one answer into text. Option ids become the titles the Flow shows,
// lists become "a, b" and yes/no answers use the given words.
export const formatFlowResponseValue = (value, options = {}) => {
  const { optionTitles = {}, yes, no } = options;
  if (value === null || value === undefined || value === '') return '—';
  if (typeof value === 'boolean' && yes && no) return value ? yes : no;
  if (Array.isArray(value) && value.every(isPrimitive)) {
    if (!value.length) return '—';
    return value.map(item => optionTitles[item] ?? String(item)).join(', ');
  }
  if (typeof value === 'object') return JSON.stringify(value, null, 2);

  return optionTitles[value] ?? String(value);
};

// details: { fieldLabels, fieldOptions, copiedFields, yes, no }, all optional.
// They come from the Flow saved in Chatwoot; an unknown Flow falls back to the
// field names.
export const buildFlowResponseEntries = (response, details = {}) => {
  const {
    fieldLabels = {},
    fieldOptions = {},
    copiedFields = [],
    yes,
    no,
  } = details;
  const entries = isPlainObject(response)
    ? Object.entries(response)
    : [['response', response]];

  return entries
    .filter(([key]) => key !== 'flow_token')
    .map(([key, value]) => ({
      key,
      label: fieldLabels[key] || formatFlowResponseLabel(key),
      value: formatFlowResponseValue(value, {
        optionTitles: isPlainObject(fieldOptions[key]) ? fieldOptions[key] : {},
        yes,
        no,
      }),
      copied: copiedFields.includes(key),
    }));
};
