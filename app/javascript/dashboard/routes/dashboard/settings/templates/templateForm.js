// Rules of the "New template" form (WhatsApp Cloud). The server checks the same
// ones in app/services/whatsapp/templates/meta_rules.rb before calling Meta.
// https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/components

export const LIMITS = {
  name: 512,
  headerText: 60,
  body: 1024,
  footer: 60,
  buttonText: 40,
  url: 2000,
  copyCode: 20,
  sample: 200,
  buttons: 10,
  codeExpirationMin: 1,
  codeExpirationMax: 90,
};

export const CATEGORIES = ['MARKETING', 'UTILITY', 'AUTHENTICATION'];
export const HEADER_FORMATS = ['NONE', 'TEXT', 'IMAGE', 'VIDEO', 'DOCUMENT'];
export const EDITABLE_STATUSES = ['APPROVED', 'REJECTED', 'PAUSED'];

// How many of each button Meta takes in one template.
export const BUTTON_LIMITS = {
  QUICK_REPLY: LIMITS.buttons,
  URL: 2,
  PHONE_NUMBER: 1,
  COPY_CODE: 1,
};

export const SAMPLE_RULES = {
  IMAGE: { types: ['image/jpeg', 'image/png'], maxMb: 5 },
  VIDEO: { types: ['video/mp4'], maxMb: 16 },
  DOCUMENT: { types: ['application/pdf'], maxMb: 16 },
};

// Languages Meta takes in templates.
export const TEMPLATE_LANGUAGES = [
  ...['pt_BR', 'en_US', 'es', 'af', 'sq', 'ar', 'az', 'bn', 'bg', 'ca'],
  ...['zh_CN', 'zh_HK', 'zh_TW', 'hr', 'cs', 'da', 'nl', 'en', 'en_GB', 'et'],
  ...['fil', 'fi', 'fr', 'ka', 'de', 'el', 'gu', 'ha', 'he', 'hi', 'hu', 'id'],
  ...['ga', 'it', 'ja', 'kn', 'kk', 'rw_RW', 'ko', 'ky_KG', 'lo', 'lv', 'lt'],
  ...['mk', 'ms', 'ml', 'mr', 'nb', 'fa', 'pl', 'pt_PT', 'pa', 'ro', 'ru'],
  ...['sr', 'sk', 'sl', 'es_AR', 'es_ES', 'es_MX', 'sw', 'sv', 'ta', 'te'],
  ...['th', 'tr', 'uk', 'ur', 'uz', 'vi', 'zu'],
];

const VARIABLE = /\{\{([^{}]*)\}\}/g;
const EDGE_VARIABLE = /^\{\{[^{}]*\}\}|\{\{[^{}]*\}\}$/;
const ADJACENT_VARIABLES = /\}\}\s*\{\{/;
const NAME_PATTERN = /^[a-z0-9_]+$/;
const PHONE_PATTERN = /^\+?\d{6,20}$/;
const URL_PATTERN = /^https?:\/\/\S+$/;

const upper = value => String(value || '').toUpperCase();
const trimmed = value => String(value ?? '').trim();

export const isMediaFormat = format => Boolean(SAMPLE_RULES[format]);

export const emptyForm = () => ({
  name: '',
  language: 'pt_BR',
  category: 'UTILITY',
  header: { format: 'NONE', text: '', example: '' },
  body: { text: '', examples: [], add_security_recommendation: true },
  footer: { text: '', code_expiration_minutes: '' },
  buttons: [],
  call_permission: false,
});

export const emptyButton = type => ({
  type,
  text: '',
  url: '',
  example: '',
  phone_number: '',
});

// "Atualização do Pedido" => "atualizacao_do_pedido"
export const normalizeName = value =>
  trimmed(value)
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9_]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, LIMITS.name);

export const variableNames = text =>
  [...String(text || '').matchAll(VARIABLE)].map(match => match[1].trim());

const positionalNumbers = text => [
  ...new Set(
    variableNames(text)
      .filter(name => /^[1-9]\d*$/.test(name))
      .map(Number)
  ),
];

// One sample for each number, even when the text repeats it.
export const sampleCount = text =>
  Math.min(Math.max(0, ...positionalNumbers(text)), LIMITS.sample);

export const nextVariable = text => `{{${sampleCount(text) + 1}}}`;

// The number goes to the end of the link, the only place Meta takes it.
export const canAddUrlVariable = url =>
  Boolean(trimmed(url)) && !variableNames(url).length;

export const fillVariables = (text, examples = []) =>
  String(text || '').replace(
    VARIABLE,
    (match, name) => trimmed(examples[Number(name) - 1]) || match
  );

export const canAddButton = (form, type) =>
  !form.call_permission &&
  form.buttons.length < LIMITS.buttons &&
  form.buttons.filter(button => button.type === type).length <
    BUTTON_LIMITS[type];

export const canAddCallPermission = form =>
  !form.call_permission && !form.buttons.length;

// --- Validation ------------------------------------------------------------

const required = { key: 'REQUIRED' };
const tooLong = count => ({ key: 'TOO_LONG', params: { count } });

const textError = (text, limit, maxVariables = null) => {
  if (!text) return required;
  if (text.length > limit) return tooLong(limit);

  const names = variableNames(text);
  if (!names.length) return null;
  if (names.some(name => !/^[1-9]\d*$/.test(name)))
    return { key: 'VARIABLE_FORMAT' };

  const numbers = positionalNumbers(text);
  if (Math.max(...numbers) !== numbers.length) return { key: 'VARIABLE_ORDER' };
  if (maxVariables && numbers.length > maxVariables)
    return { key: 'TOO_MANY_VARIABLES' };
  return ADJACENT_VARIABLES.test(text) ? { key: 'ADJACENT_VARIABLES' } : null;
};

const samplesError = (text, examples) => {
  const samples = Array.from({ length: sampleCount(text) }, (_, index) =>
    trimmed(examples[index])
  );
  if (samples.some(sample => !sample)) return { key: 'SAMPLES_REQUIRED' };
  return samples.some(sample => sample.length > LIMITS.sample)
    ? tooLong(LIMITS.sample)
    : null;
};

const headerErrors = ({ header, call_permission: callPermission }, sample) => {
  if (isMediaFormat(header.format)) {
    return {
      'header.format': callPermission && { key: 'CALL_PERMISSION_HEADER' },
      'header.sample': !sample && { key: 'SAMPLE_REQUIRED' },
    };
  }
  if (header.format !== 'TEXT') return {};

  const text = trimmed(header.text);
  const error = textError(text, LIMITS.headerText, 1);
  return {
    'header.format': callPermission &&
      variableNames(text).length && { key: 'CALL_PERMISSION_HEADER' },
    'header.text': error,
    'header.examples': !error && samplesError(text, [header.example]),
  };
};

const bodyErrors = ({ body }) => {
  const text = trimmed(body.text);
  const error = EDGE_VARIABLE.test(text)
    ? { key: 'EDGE_VARIABLES' }
    : textError(text, LIMITS.body);
  return {
    'body.text': error,
    'body.examples': !error && samplesError(text, body.examples),
  };
};

const footerErrors = ({ footer }) => {
  const text = trimmed(footer.text);
  if (text.length > LIMITS.footer)
    return { 'footer.text': tooLong(LIMITS.footer) };
  return {
    'footer.text': variableNames(text).length && { key: 'FOOTER_VARIABLES' },
  };
};

const urlError = url => {
  if (!URL_PATTERN.test(url)) return { key: 'URL_FORMAT' };
  if (url.length > LIMITS.url) return tooLong(LIMITS.url);

  const names = variableNames(url);
  if (!names.length) return null;
  return names.length === 1 && url.endsWith('{{1}}')
    ? null
    : { key: 'URL_VARIABLE' };
};

const requiredText = (value, limit) => {
  if (!value) return required;
  return value.length > limit ? tooLong(limit) : null;
};

const buttonErrors = (button, index) => {
  const field = `buttons.${index}`;
  const example = trimmed(button.example);
  if (button.type === 'COPY_CODE')
    return { [`${field}.example`]: requiredText(example, LIMITS.copyCode) };

  const errors = {
    [`${field}.text`]: requiredText(trimmed(button.text), LIMITS.buttonText),
  };
  if (button.type === 'URL') {
    const url = trimmed(button.url);
    errors[`${field}.url`] = urlError(url);
    errors[`${field}.example`] = variableNames(url).length &&
      !example && { key: 'SAMPLES_REQUIRED' };
  }
  if (button.type === 'PHONE_NUMBER') {
    errors[`${field}.phone_number`] = !PHONE_PATTERN.test(
      trimmed(button.phone_number)
    ) && { key: 'PHONE_FORMAT' };
  }
  return errors;
};

const authenticationErrors = ({ footer }) => {
  const minutes = trimmed(footer.code_expiration_minutes);
  if (!minutes) return {};

  const valid =
    /^\d+$/.test(minutes) &&
    Number(minutes) >= LIMITS.codeExpirationMin &&
    Number(minutes) <= LIMITS.codeExpirationMax;
  return {
    'footer.code_expiration_minutes': !valid && { key: 'CODE_EXPIRATION' },
  };
};

const nameError = value => {
  const name = trimmed(value);
  if (!name) return { key: 'NAME_REQUIRED' };
  if (!NAME_PATTERN.test(name)) return { key: 'NAME_FORMAT' };
  return name.length > LIMITS.name ? tooLong(LIMITS.name) : null;
};

/**
 * @returns {Object} { [field]: { key, params } }, with the field names the
 * server uses in its own errors; empty when Meta should accept the format.
 */
export const validateForm = (form, { sample = null, inboxId } = {}) => {
  const errors = {
    inbox: !inboxId && { key: 'INBOX_REQUIRED' },
    name: nameError(form.name),
    ...(form.category === 'AUTHENTICATION'
      ? authenticationErrors(form)
      : {
          ...headerErrors(form, sample),
          ...bodyErrors(form),
          ...footerErrors(form),
          ...Object.assign({}, ...form.buttons.map(buttonErrors)),
        }),
  };
  return Object.fromEntries(
    Object.entries(errors).filter(([, error]) => error)
  );
};

export const sampleFileError = (file, format) => {
  const rule = SAMPLE_RULES[format];
  if (!rule || !file) return null;
  if (!rule.types.includes(file.type)) return { key: `SAMPLE_TYPE_${format}` };
  return file.size > rule.maxMb * 1024 * 1024
    ? { key: 'SAMPLE_SIZE', params: { count: rule.maxMb } }
    : null;
};

// Only what the chosen category uses, without leftovers of fields now hidden.
export const buildPayload = form => {
  const base = {
    name: trimmed(form.name),
    language: form.language,
    category: form.category,
  };
  if (form.category === 'AUTHENTICATION') {
    return {
      ...base,
      body: {
        add_security_recommendation: form.body.add_security_recommendation,
      },
      footer: {
        code_expiration_minutes: trimmed(form.footer.code_expiration_minutes),
      },
    };
  }

  const isText = form.header.format === 'TEXT';
  return {
    ...base,
    header: {
      format: form.header.format,
      ...(isText && {
        text: trimmed(form.header.text),
        example: trimmed(form.header.example),
      }),
    },
    body: {
      text: trimmed(form.body.text),
      examples: Array.from({ length: sampleCount(form.body.text) }, (_, i) =>
        trimmed(form.body.examples[i])
      ),
    },
    footer: { text: trimmed(form.footer.text) },
    buttons: form.call_permission ? [] : form.buttons,
    call_permission: form.call_permission,
  };
};

// --- Templates saved at Meta -------------------------------------------------

const component = (template, type) =>
  (template?.components || []).find(item => upper(item.type) === type);

const first = value => (Array.isArray(value) ? value[0] : value);

// Meta gives the copy code button of an authentication template as a link.
const isOtpCopyCode = button =>
  (upper(button.type) === 'OTP' && upper(button.otp_type) === 'COPY_CODE') ||
  (upper(button.type) === 'URL' &&
    String(button.url).includes('otp_type=COPY_CODE'));

const SUPPORTED_COMPONENTS = [
  'HEADER',
  'BODY',
  'FOOTER',
  'BUTTONS',
  'CALL_PERMISSION_REQUEST',
];

// Flows, catalogs, carousels, offers, locations and named variables have
// fields this form does not: saving them from here would lose content.
export const isSupportedTemplate = template => {
  if (upper(template?.parameter_format) === 'NAMED') return false;

  const components = template?.components;
  if (!Array.isArray(components) || !components.length) return false;
  if (
    !components.every(item => SUPPORTED_COMPONENTS.includes(upper(item.type)))
  )
    return false;

  const header = component(template, 'HEADER');
  if (header && !HEADER_FORMATS.includes(upper(header.format))) return false;

  const buttons = component(template, 'BUTTONS')?.buttons || [];
  return upper(template.category) === 'AUTHENTICATION'
    ? buttons.every(isOtpCopyCode)
    : buttons.every(button => BUTTON_LIMITS[upper(button.type)]);
};

// Meta can answer with the whole link as the sample; the form asks its end only.
const buttonSample = ({ url, example }) => {
  const sample = String(first(example) ?? '');
  const start = url?.split('{{')[0];
  return start && sample.startsWith(start)
    ? sample.slice(start.length)
    : sample;
};

const formButton = button => ({
  ...emptyButton(upper(button.type)),
  text: button.text || '',
  url: button.url || '',
  example: buttonSample(button),
  phone_number: button.phone_number || '',
});

export const formFromTemplate = (template, { copy = false } = {}) => {
  const header = component(template, 'HEADER');
  const body = component(template, 'BODY');
  const footer = component(template, 'FOOTER');
  const isAuthentication = upper(template.category) === 'AUTHENTICATION';
  const form = emptyForm();

  return {
    ...form,
    name: copy
      ? `${template.name.slice(0, LIMITS.name - 6)}_copia`
      : template.name,
    language: template.language,
    category: upper(template.category),
    header: {
      format: upper(header?.format) || 'NONE',
      text: header?.text || '',
      example: String(first(header?.example?.header_text) ?? ''),
    },
    body: {
      text: isAuthentication ? '' : body?.text || '',
      examples: (first(body?.example?.body_text) || []).map(String),
      add_security_recommendation: Boolean(body?.add_security_recommendation),
    },
    footer: {
      text: isAuthentication ? '' : footer?.text || '',
      code_expiration_minutes: String(footer?.code_expiration_minutes ?? ''),
    },
    buttons: isAuthentication
      ? []
      : (component(template, 'BUTTONS')?.buttons || []).map(formButton),
    call_permission: Boolean(component(template, 'CALL_PERMISSION_REQUEST')),
  };
};

// The link of the header media, when Meta's copy already has one.
export const headerMediaUrl = template => {
  const url = first(component(template, 'HEADER')?.example?.header_handle);
  return /^https:\/\//.test(url || '') ? url : '';
};

// --- WhatsApp text -----------------------------------------------------------

const FORMATTED =
  /(```[\s\S]+?```|\*[^*\n]+\*|(?<![\p{L}\p{N}])_[^_\n]+_(?![\p{L}\p{N}])|~[^~\n]+~)/u;
const MARKS = { '*': 'bold', _: 'italic', '~': 'strike' };

/** Splits "Olá *Ana*" in pieces with their style, as WhatsApp shows it. */
export const formattedParts = text =>
  String(text || '')
    .split(FORMATTED)
    // Splitting by one group leaves the matches in the odd positions.
    .map((part, index) => {
      if (index % 2 === 0) return { text: part, style: '' };
      return part.startsWith('```')
        ? { text: part.slice(3, -3), style: 'mono' }
        : { text: part.slice(1, -1), style: MARKS[part[0]] };
    })
    .filter(part => part.text);
