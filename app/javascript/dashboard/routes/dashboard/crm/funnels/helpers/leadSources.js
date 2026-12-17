// Inboxes where a lead can open a conversation without sending a message.
export const LEAD_SOURCE_INBOX_CHANNELS = [
  'Channel::Api',
  'Channel::WebWidget',
  'Channel::Email',
  'Channel::Whatsapp',
  'Channel::Sms',
  'Channel::TwilioSms',
];

export const LEAD_SOURCE_MAPPING_FIELDS = [
  'name',
  'email',
  'phone',
  'title',
  'value',
  'notes',
];

export const LEAD_SOURCE_MAX_LABELS = 20;

// Form fields of a source (same rules as Crm::LeadSources::FieldConfig).
export const LEAD_SOURCE_STANDARD_FIELDS = LEAD_SOURCE_MAPPING_FIELDS;
export const LEAD_SOURCE_FIXED_FIELDS = ['name', 'email', 'phone'];
export const LEAD_SOURCE_CUSTOM_TYPES = [
  'text',
  'number',
  'date',
  'list',
  'checkbox',
];
export const LEAD_SOURCE_MAX_CUSTOM_FIELDS = 20;
export const LEAD_SOURCE_FIELD_KEY_MAX = 40;
// Names the address reads when a standard field has no form name.
export const LEAD_SOURCE_DEFAULT_FORM_NAMES = {
  name: 'nome',
  email: 'email',
  phone: 'telefone',
  title: 'titulo',
  value: 'valor',
  notes: 'mensagem',
};

export const isCustomField = field => field?.kind === 'custom';

// Keys a custom field cannot use: the standard fields and the contact's own
// attributes (the server also refuses them).
export const LEAD_SOURCE_RESERVED_KEYS = [
  ...LEAD_SOURCE_MAPPING_FIELDS,
  'phone_number',
  'identifier',
  'country_code',
  'city',
  'company_name',
  'created_at',
  'last_activity_at',
  'referer',
  'blocked',
];

const FIELD_KEY_FORMAT = /^[a-z][a-z0-9_]{0,39}$/;
const FORM_KEY_FORMAT = /^[^.\s][^\s]{0,99}$/;

const standardField = (key, field = {}) => {
  const fixed = LEAD_SOURCE_FIXED_FIELDS.includes(key);
  const enabled = fixed || field.enabled !== false;
  return {
    key,
    kind: 'standard',
    enabled,
    required: enabled && !!field.required,
    form_key: field.form_key || '',
  };
};

// Standard fields first (all six), then the custom ones. Sources saved before
// the form fields only have field_mapping.
export const sourceFormFields = source => {
  const list = Array.isArray(source?.form_fields) ? source.form_fields : [];
  const mapping = source?.field_mapping || {};
  const standard = LEAD_SOURCE_STANDARD_FIELDS.map(key => {
    const saved = list.find(
      field => !isCustomField(field) && field.key === key
    );
    return standardField(key, saved || { form_key: mapping[key] || '' });
  });
  const custom = list.filter(isCustomField).map(field => ({
    key: field.key,
    kind: 'custom',
    label: field.label || '',
    type: field.type || 'text',
    options: [...(field.options || [])],
    enabled: field.enabled !== false,
    required: field.enabled !== false && !!field.required,
    form_key: field.form_key || '',
  }));
  return [...standard, ...custom];
};

export const fieldFormName = field =>
  field.form_key?.trim() ||
  LEAD_SOURCE_DEFAULT_FORM_NAMES[field.key] ||
  field.key;

// Problems with the form names of the fields turned on, by field key:
// 'INVALID' (spaces or a leading dot) or 'TAKEN' (two fields, same name).
export const formNameErrors = fields => {
  const errors = {};
  const seen = {};
  fields
    .filter(field => field.enabled)
    .forEach(field => {
      const typed = (field.form_key || '').trim();
      if (typed && !FORM_KEY_FORMAT.test(typed)) {
        errors[field.key] = 'INVALID';
        return;
      }
      const name = fieldFormName({ ...field, form_key: typed }).toLowerCase();
      if (seen[name]) errors[field.key] = 'TAKEN';
      else seen[name] = true;
    });
  return errors;
};

export const cleanOptions = options => [
  ...new Set(
    (options || []).map(option => String(option).trim()).filter(Boolean)
  ),
];

// Problem with a new custom field: 'LABEL_REQUIRED', 'KEY_INVALID',
// 'KEY_TAKEN' or 'OPTIONS_REQUIRED'; '' when it can be added.
export const customFieldError = (field, fields) => {
  if (!field.label?.trim()) return 'LABEL_REQUIRED';
  if (!FIELD_KEY_FORMAT.test(field.key || '')) return 'KEY_INVALID';
  const taken =
    LEAD_SOURCE_RESERVED_KEYS.includes(field.key) ||
    fields.some(item => item.key === field.key);
  if (taken) return 'KEY_TAKEN';
  if (field.type === 'list' && !cleanOptions(field.options).length) {
    return 'OPTIONS_REQUIRED';
  }
  return '';
};

// What the form sends to the server.
export const formFieldsPayload = fields =>
  fields.map(field => {
    const base = {
      key: field.key,
      kind: isCustomField(field) ? 'custom' : 'standard',
      enabled: !!field.enabled,
      required: !!field.enabled && !!field.required,
      form_key: (field.form_key || '').trim(),
    };
    if (!isCustomField(field)) return base;
    return {
      ...base,
      label: field.label.trim(),
      type: field.type,
      options: field.type === 'list' ? cleanOptions(field.options) : [],
    };
  });

// "Data do evento" -> "data_do_evento": lower case, no accents, starts with a
// letter.
export const fieldKeyFromLabel = label => {
  const key = String(label || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');
  if (!key) return '';
  const prefixed = /^[a-z]/.test(key) ? key : `campo_${key}`;
  return prefixed.slice(0, LEAD_SOURCE_FIELD_KEY_MAX).replace(/_+$/, '');
};

// Required form names, as the address checks them: sources with the contact
// rule need the name and an e-mail or a phone.
export const requiredFormNames = (fields, requireContact, orWord) => {
  const names = [];
  const byKey = key => fields.find(f => !isCustomField(f) && f.key === key);
  if (requireContact) {
    names.push(fieldFormName(byKey('name')));
    names.push(
      `${fieldFormName(byKey('email'))} ${orWord} ${fieldFormName(byKey('phone'))}`
    );
  }
  fields
    .filter(field => field.enabled && field.required)
    .forEach(field => {
      const name = fieldFormName(field);
      if (!names.includes(name)) names.push(name);
    });
  return names;
};

const STANDARD_SAMPLES = {
  email: () => 'maria@example.com',
  phone: () => '+55 11 90000-0000',
  value: () => '1500',
};

const CUSTOM_SAMPLES = {
  number: () => 10,
  date: () => '2026-12-31',
  list: field => field.options?.[0] || '',
  checkbox: () => true,
};

// Example lead with the fields turned on, keyed by their form names.
// texts: { name, title, notes, text } sample texts in the user language.
export const leadSample = (fields, texts) =>
  Object.fromEntries(
    fields
      .filter(field => field.enabled)
      .map(field => {
        let value;
        if (isCustomField(field)) {
          const sample = CUSTOM_SAMPLES[field.type];
          value = sample ? sample(field) : texts.text;
        } else {
          const sample = STANDARD_SAMPLES[field.key];
          value = sample ? sample() : texts[field.key];
        }
        return [fieldFormName(field), value];
      })
  );

// accepted: green; accepted with a remark (e.g. no conversation): neutral;
// test: neutral; rejected: red.
export const eventTone = event => {
  if (event?.status === 'rejected') return 'failure';
  if (event?.status === 'accepted' && !event.error_code) return 'success';
  return 'neutral';
};

export const EVENT_TONE_CLASSES = {
  success: 'bg-n-teal-3 text-n-teal-11',
  neutral: 'bg-n-alpha-2 text-n-slate-11',
  failure: 'bg-n-ruby-3 text-n-ruby-11',
};

// Administrators can always receive cards; agents only when the funnel has no
// member list or they are on it (same rule as the server).
export const assignableAgents = (agents, funnel) => {
  if (!funnel) return [];
  const members = funnel.member_ids || [];
  return (agents || []).filter(
    agent =>
      agent.role === 'administrator' ||
      !members.length ||
      members.includes(agent.id)
  );
};

export const leadSourceInboxes = inboxes =>
  (inboxes || []).filter(inbox =>
    LEAD_SOURCE_INBOX_CHANNELS.includes(inbox.channel_type)
  );

const shellQuote = value => `'${String(value).replace(/'/g, `'\\''`)}'`;

export const curlExample = (url, sample) =>
  [
    `curl -X POST ${shellQuote(url)} \\`,
    `  -H 'Content-Type: application/json' \\`,
    `  -d ${shellQuote(JSON.stringify(sample))}`,
  ].join('\n');

const escapeHtml = value =>
  String(value)
    .replace(/&/g, '&amp;')
    .replace(/"/g, '&quot;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');

const STANDARD_INPUTS = {
  email: ' type="email"',
  phone: ' type="tel"',
  value: ' inputmode="decimal"',
};

const CUSTOM_INPUTS = {
  number: ' type="number" step="any"',
  date: ' type="date"',
};

const fieldInput = (field, placeholder, required) => {
  const name = escapeHtml(fieldFormName(field));
  const attrs = required ? ' required' : '';
  const hint = escapeHtml(placeholder);
  if (!isCustomField(field) && field.key === 'notes') {
    return `  <textarea name="${name}" placeholder="${hint}"${attrs}></textarea>`;
  }
  if (isCustomField(field) && field.type === 'list') {
    const options = (field.options || []).map(
      option =>
        `    <option value="${escapeHtml(option)}">${escapeHtml(option)}</option>`
    );
    return [
      `  <select name="${name}"${attrs}>`,
      `    <option value="">${hint}</option>`,
      ...options,
      '  </select>',
    ].join('\n');
  }
  if (isCustomField(field) && field.type === 'checkbox') {
    return `  <label><input name="${name}" type="checkbox" value="sim"${attrs}> ${hint}</label>`;
  }
  const type = isCustomField(field)
    ? CUSTOM_INPUTS[field.type] || ''
    : STANDARD_INPUTS[field.key] || '';
  return `  <input name="${name}"${type} placeholder="${hint}"${attrs}>`;
};

// Plain HTML form for any website, with the fields turned on.
// texts: { name, email, phone, title, value, notes, submit } placeholders.
export const htmlFormExample = (url, fields, texts, requireContact = true) =>
  [
    `<form action="${escapeHtml(url)}" method="post">`,
    ...fields
      .filter(field => field.enabled)
      .map(field => {
        const required =
          field.required || (requireContact && field.key === 'name');
        const placeholder = isCustomField(field)
          ? field.label
          : texts[field.key];
        return fieldInput(field, placeholder, required && !!field.enabled);
      }),
    `  <button type="submit">${escapeHtml(texts.submit)}</button>`,
    '</form>',
  ].join('\n');
