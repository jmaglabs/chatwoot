// Form and simulator of a "Menu de atendimento" (TwilioVoiceMenu on the server). The limits and the rules are the
// same as the model, so the screen refuses what the server would refuse, and the simulator walks through the menus
// the way TwilioVoice::MenuFlow plays them during a call, with no call and no cost.

export const ACTIONS = [
  'inbox',
  'team',
  'agent',
  'ai',
  'menu',
  'message',
  'voicemail',
  'forward',
  'repeat',
];
export const FALLBACK_ACTIONS = ACTIONS.filter(action => action !== 'repeat');
export const TARGET_ACTIONS = ['team', 'agent', 'menu'];
export const MESSAGE_ACTIONS = ['message', 'voicemail'];
// Same rule as TwilioVoiceMenu::PHONE_NUMBER: "+", country code and number, 8 to 15 digits.
export const PHONE_NUMBER = /^\+[1-9]\d{7,14}$/;
export const AUDIO_TYPES = [
  'audio/mpeg',
  'audio/mp3',
  'audio/wav',
  'audio/x-wav',
  'audio/wave',
];
export const MAX_AUDIO_MB = 5;
export const DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];
export const MAX_STEPS = 15;

export const LIMITS = {
  name: 60,
  greeting: 1000,
  label: 40,
  message: 500,
  minTimeout: 3,
  maxTimeout: 15,
  minAttempts: 1,
  maxAttempts: 5,
};

let rowKey = 0;
const nextKey = () => {
  rowKey += 1;
  return `option-${rowKey}`;
};

export const emptyOption = digit => ({
  key: nextKey(),
  digit: digit || '',
  label: '',
  action: '',
  target_id: '',
  message: '',
  number: '',
});

// "+55 (11) 99999-0000" -> "+5511999990000", like the server; without "+" it stays as typed and fails.
export const normalizeNumber = value => {
  const text = String(value || '').trim();
  return text.startsWith('+')
    ? `+${text.replace(/\D/g, '')}`
    : text.replace(/\s/g, '');
};

export const audioProblem = file => {
  if (!file) return null;
  if (!AUDIO_TYPES.includes(file.type)) return 'AUDIO_TYPE';
  if (file.size > MAX_AUDIO_MB * 1024 * 1024) return 'AUDIO_SIZE';
  return null;
};

// The first free key, in the order of a phone keypad.
export const nextDigit = options =>
  DIGITS.find(digit => !options.some(option => option.digit === digit)) || '';

// Nothing comes chosen: each key and the fallback start empty.
export const emptyForm = () => ({
  name: '',
  greeting: '',
  timeout_seconds: 5,
  max_attempts: 3,
  options: [emptyOption('1')],
  fallback: { action: '', target_id: '', message: '', number: '' },
  greeting_audio: null,
});

const stepFrom = step => ({
  action: step?.action || '',
  target_id: step?.target_id ?? '',
  message: step?.message || '',
  number: step?.number || '',
});

export const formFromMenu = menu => ({
  name: menu.name || '',
  greeting: menu.greeting || '',
  timeout_seconds: menu.timeout_seconds ?? 5,
  max_attempts: menu.max_attempts ?? 3,
  options: (menu.options || []).map(option => ({
    key: nextKey(),
    digit: option.digit,
    label: option.label || '',
    ...stepFrom(option),
  })),
  fallback: stepFrom(menu.fallback),
  greeting_audio: menu.greeting_audio || null,
});

const stepPayload = step => ({
  action: step.action,
  target_id:
    TARGET_ACTIONS.includes(step.action) && step.target_id !== ''
      ? Number(step.target_id)
      : null,
  message: MESSAGE_ACTIONS.includes(step.action) ? step.message.trim() : '',
  number: step.action === 'forward' ? normalizeNumber(step.number) : '',
});

export const buildPayload = form => ({
  name: form.name.trim(),
  greeting: form.greeting.trim(),
  timeout_seconds: Number(form.timeout_seconds),
  max_attempts: Number(form.max_attempts),
  options: form.options.map(option => ({
    digit: option.digit,
    label: option.label.trim(),
    ...stepPayload(option),
  })),
  fallback: stepPayload(form.fallback),
});

const inRange = (value, min, max) => {
  const number = Number(value);
  return Number.isInteger(number) && number >= min && number <= max;
};

// { field: errorCode }; fields are "name", "options.<key>.label", "fallback.action"...
const stepErrors = (step, prefix, allowed) => {
  if (!allowed.includes(step.action)) return { [`${prefix}.action`]: 'ACTION' };
  if (TARGET_ACTIONS.includes(step.action) && !step.target_id)
    return { [`${prefix}.target_id`]: `TARGET_${step.action.toUpperCase()}` };
  if (step.action === 'message' && !step.message.trim())
    return { [`${prefix}.message`]: 'MESSAGE' };
  if (
    step.action === 'forward' &&
    !PHONE_NUMBER.test(normalizeNumber(step.number))
  )
    return { [`${prefix}.number`]: 'NUMBER' };
  return {};
};

export const validateForm = form => {
  const errors = {};
  if (!form.name.trim()) errors.name = 'NAME';
  if (!form.greeting.trim()) errors.greeting = 'GREETING';
  if (!inRange(form.timeout_seconds, LIMITS.minTimeout, LIMITS.maxTimeout))
    errors.timeout_seconds = 'TIMEOUT';
  if (!inRange(form.max_attempts, LIMITS.minAttempts, LIMITS.maxAttempts))
    errors.max_attempts = 'ATTEMPTS';
  if (!form.options.length) errors.options = 'NO_OPTIONS';

  form.options.forEach(option => {
    const prefix = `options.${option.key}`;
    if (!DIGITS.includes(option.digit)) errors[`${prefix}.digit`] = 'DIGIT';
    else if (form.options.filter(o => o.digit === option.digit).length > 1)
      errors[`${prefix}.digit`] = 'REPEATED_DIGIT';
    if (!option.label.trim()) errors[`${prefix}.label`] = 'LABEL';
    Object.assign(errors, stepErrors(option, prefix, ACTIONS));
  });
  Object.assign(
    errors,
    stepErrors(form.fallback, 'fallback', FALLBACK_ACTIONS)
  );
  return errors;
};

// Codes of the server ("options.repeated_digit") that the screen can name.
export const SERVER_ERRORS = {
  'name.taken': 'NAME_TAKEN',
  'name.blank': 'NAME',
  'greeting.blank': 'GREETING',
  'options.blank': 'NO_OPTIONS',
  'options.repeated_digit': 'REPEATED_DIGIT',
  'options.invalid_team': 'TARGET_GONE',
  'options.invalid_agent': 'TARGET_GONE',
  'options.invalid_menu': 'TARGET_GONE',
  'fallback.invalid_team': 'TARGET_GONE',
  'fallback.invalid_agent': 'TARGET_GONE',
  'fallback.invalid_menu': 'TARGET_GONE',
  'options.invalid_number': 'NUMBER',
  'fallback.invalid_number': 'NUMBER',
  'greeting_audio.invalid_audio_type': 'AUDIO_TYPE',
  'greeting_audio.audio_too_large': 'AUDIO_SIZE',
};

// Any forward key: the screen warns that Twilio charges the minutes of the call to the external number.
export const forwardsOut = form =>
  [...form.options, form.fallback].some(step => step.action === 'forward');

export const serverErrorCode = codes =>
  (codes || []).map(code => SERVER_ERRORS[code]).find(Boolean) || null;

// ---- Simulator -----------------------------------------------------------
// A line is { kind: 'menu' | 'customer' | 'result', key, params }; the screen translates the key.

const menuLines = (menu, prefix) => [
  ...(prefix ? [{ kind: 'menu', key: prefix, params: {} }] : []),
  menu.greeting_audio
    ? {
        kind: 'menu',
        key: 'PLAYS',
        params: { name: menu.greeting_audio.filename || '' },
      }
    : { kind: 'menu', key: 'SAYS', params: { text: menu.greeting } },
];

export const startSimulation = menu => ({
  menu,
  step: 1,
  attempts: 0,
  choices: [],
  ended: false,
  lines: menuLines(menu),
});

const end = (state, line, extra = {}) => ({
  ...state,
  ...extra,
  ended: true,
  lines: [...state.lines, line],
});

const ringInbox = (state, reason) =>
  end(state, {
    kind: 'result',
    key: reason ? `RINGS_INBOX_${reason}` : 'RINGS_INBOX',
    params: {},
  });

const open = (state, menu, extra = {}) => {
  const step = state.step + 1;
  if (step > MAX_STEPS) return ringInbox(state, 'TOO_MANY_STEPS');
  return {
    ...state,
    ...extra,
    menu,
    step,
    attempts: extra.attempts ?? 0,
    lines: [...state.lines, ...menuLines(menu, extra.prefix)],
  };
};

// ctx: { menuById(id), teamName(id), agentName(id) }; a target that is gone rings the inbox, like the server.
const apply = (state, step, ctx) => {
  const { action, target_id: targetId } = step;
  if (action === 'repeat') return open(state, state.menu);
  if (action === 'menu') {
    const menu = ctx.menuById(targetId);
    return menu ? open(state, menu) : ringInbox(state, 'MENU_MISSING');
  }
  if (action === 'message')
    return end(state, {
      kind: 'result',
      key: 'MESSAGE',
      params: { text: step.message },
    });
  if (action === 'team') {
    const name = ctx.teamName(targetId);
    return name
      ? end(state, { kind: 'result', key: 'RINGS_TEAM', params: { name } })
      : ringInbox(state, 'TARGET_MISSING');
  }
  if (action === 'agent') {
    const name = ctx.agentName(targetId);
    return name
      ? end(state, { kind: 'result', key: 'RINGS_AGENT', params: { name } })
      : ringInbox(state, 'TARGET_MISSING');
  }
  if (action === 'ai')
    return end(state, { kind: 'result', key: 'AI', params: {} });
  if (action === 'voicemail')
    return end(state, {
      kind: 'result',
      key: step.message ? 'VOICEMAIL_SAYS' : 'VOICEMAIL',
      params: { text: step.message },
    });
  if (action === 'forward') {
    const number = normalizeNumber(step.number);
    return PHONE_NUMBER.test(number)
      ? end(state, { kind: 'result', key: 'FORWARD', params: { number } })
      : ringInbox(state);
  }
  return ringInbox(state);
};

// digit null: the customer pressed nothing until the wait time ended.
export const pressKey = (state, digit, ctx) => {
  if (state.ended) return state;

  const pressed = {
    kind: 'customer',
    key: digit ? 'PRESSED' : 'NO_INPUT',
    params: { digit },
  };
  const current = { ...state, lines: [...state.lines, pressed] };
  const option = digit && state.menu.options.find(o => o.digit === digit);

  if (option) {
    return apply(
      { ...current, choices: [...state.choices, `${digit} · ${option.label}`] },
      option,
      ctx
    );
  }

  const attempts = state.attempts + 1;
  if (attempts < Number(state.menu.max_attempts)) {
    return open(current, state.menu, {
      attempts,
      prefix: digit ? 'INVALID' : 'NOTHING',
    });
  }
  return apply(
    {
      ...current,
      lines: [...current.lines, { kind: 'menu', key: 'FALLBACK', params: {} }],
    },
    state.menu.fallback,
    ctx
  );
};
