import {
  buildPayload,
  emptyForm,
  emptyOption,
  formFromMenu,
  MAX_STEPS,
  nextDigit,
  pressKey,
  serverErrorCode,
  startSimulation,
  validateForm,
} from '../menuForm';

const option = (digit, action, extra = {}) => ({
  ...emptyOption(digit),
  label: `Opção ${digit}`,
  action,
  ...extra,
});

const validForm = () => ({
  ...emptyForm(),
  name: ' [TESTE] Principal ',
  greeting: 'Para vendas, digite 1.',
  options: [option('1', 'team', { target_id: 7 })],
  fallback: { action: 'inbox', target_id: '', message: '' },
});

const menu = (id, options, extra = {}) => ({
  id,
  name: `Menu ${id}`,
  greeting: `Saudação ${id}`,
  max_attempts: 2,
  options,
  fallback: { action: 'inbox' },
  ...extra,
});

const ctxFor = menus => ({
  menuById: id => menus.find(item => item.id === id),
  teamName: id => ({ 7: 'Suporte' })[id],
  agentName: id => ({ 3: 'Ana' })[id],
});

const keys = state => state.lines.map(line => line.key);

describe('menuForm', () => {
  it('starts with nothing chosen', () => {
    const form = emptyForm();
    expect(form.options[0].action).toBe('');
    expect(form.fallback.action).toBe('');
    expect(validateForm(form)).toMatchObject({
      name: 'NAME',
      greeting: 'GREETING',
      'fallback.action': 'ACTION',
    });
  });

  it('accepts a complete menu and builds what the server expects', () => {
    const form = validForm();
    expect(validateForm(form)).toEqual({});
    expect(buildPayload(form)).toEqual({
      name: '[TESTE] Principal',
      greeting: 'Para vendas, digite 1.',
      timeout_seconds: 5,
      max_attempts: 3,
      options: [
        {
          digit: '1',
          label: 'Opção 1',
          action: 'team',
          target_id: 7,
          message: '',
        },
      ],
      fallback: { action: 'inbox', target_id: null, message: '' },
    });
  });

  it('names each wrong field', () => {
    const form = validForm();
    const [first] = form.options;
    const second = option('1', 'message');
    const third = option('2', 'menu');
    form.options.push(second, third);
    form.timeout_seconds = 30;
    form.max_attempts = 0;
    form.fallback = { action: 'repeat', target_id: '', message: '' };

    expect(validateForm(form)).toEqual({
      timeout_seconds: 'TIMEOUT',
      max_attempts: 'ATTEMPTS',
      [`options.${first.key}.digit`]: 'REPEATED_DIGIT',
      [`options.${second.key}.digit`]: 'REPEATED_DIGIT',
      [`options.${second.key}.message`]: 'MESSAGE',
      [`options.${third.key}.target_id`]: 'TARGET_MENU',
      'fallback.action': 'ACTION',
    });
  });

  it('asks for at least one key', () => {
    expect(validateForm({ ...validForm(), options: [] }).options).toBe(
      'NO_OPTIONS'
    );
  });

  it('picks the next free key', () => {
    expect(nextDigit([option('1', 'ai'), option('2', 'ai')])).toBe('3');
  });

  it('reads a saved menu back', () => {
    const form = formFromMenu(
      menu(5, [
        { digit: '4', label: 'Fim', action: 'message', message: 'Tchau' },
      ])
    );
    expect(form.options[0]).toMatchObject({
      digit: '4',
      action: 'message',
      message: 'Tchau',
      target_id: '',
    });
  });

  it('maps the server codes', () => {
    expect(serverErrorCode(['name.taken'])).toBe('NAME_TAKEN');
    expect(serverErrorCode(['options.invalid_team'])).toBe('TARGET_GONE');
    expect(serverErrorCode(['unknown'])).toBeNull();
  });
});

describe('menu simulator', () => {
  it('rings the team of the key and keeps the choice', () => {
    const main = menu(1, [
      { digit: '2', label: 'Suporte', action: 'team', target_id: 7 },
    ]);
    const state = pressKey(startSimulation(main), '2', ctxFor([main]));
    expect(state.ended).toBe(true);
    expect(state.choices).toEqual(['2 · Suporte']);
    expect(state.lines.at(-1)).toMatchObject({
      key: 'RINGS_TEAM',
      params: { name: 'Suporte' },
    });
  });

  it('opens a submenu and records both choices', () => {
    const sub = menu(2, [
      { digit: '1', label: 'Ana', action: 'agent', target_id: 3 },
    ]);
    const main = menu(1, [
      { digit: '9', label: 'Mais', action: 'menu', target_id: 2 },
    ]);
    const ctx = ctxFor([main, sub]);
    let state = pressKey(startSimulation(main), '9', ctx);
    expect(state.menu.id).toBe(2);
    state = pressKey(state, '1', ctx);
    expect(state.choices).toEqual(['9 · Mais', '1 · Ana']);
    expect(state.lines.at(-1).key).toBe('RINGS_AGENT');
  });

  it('repeats after a wrong key or silence, then uses the fallback', () => {
    const main = menu(1, [{ digit: '1', label: 'A', action: 'ai' }], {
      fallback: { action: 'message', message: 'Até logo' },
    });
    const ctx = ctxFor([main]);
    let state = pressKey(startSimulation(main), '5', ctx);
    expect(state.ended).toBe(false);
    expect(keys(state)).toContain('INVALID');
    state = pressKey(state, null, ctx);
    expect(state.ended).toBe(true);
    expect(keys(state).slice(-3)).toEqual(['NO_INPUT', 'FALLBACK', 'MESSAGE']);
  });

  it('never traps the customer in menus that open each other', () => {
    const first = menu(1, [
      { digit: '1', label: 'Ir', action: 'menu', target_id: 2 },
    ]);
    const second = menu(2, [
      { digit: '1', label: 'Voltar', action: 'menu', target_id: 1 },
    ]);
    const ctx = ctxFor([first, second]);
    let state = startSimulation(first);
    for (let press = 0; press < MAX_STEPS + 2 && !state.ended; press += 1)
      state = pressKey(state, '1', ctx);
    expect(state.ended).toBe(true);
    expect(state.lines.at(-1).key).toBe('RINGS_INBOX_TOO_MANY_STEPS');
  });

  it('rings the whole inbox when the target is gone', () => {
    const main = menu(1, [
      { digit: '1', label: 'X', action: 'menu', target_id: 99 },
      { digit: '2', label: 'Y', action: 'team', target_id: 98 },
    ]);
    const ctx = ctxFor([main]);
    expect(pressKey(startSimulation(main), '1', ctx).lines.at(-1).key).toBe(
      'RINGS_INBOX_MENU_MISSING'
    );
    expect(pressKey(startSimulation(main), '2', ctx).lines.at(-1).key).toBe(
      'RINGS_INBOX_TARGET_MISSING'
    );
  });

  it('ignores keys after the end', () => {
    const main = menu(1, [{ digit: '1', label: 'A', action: 'inbox' }]);
    const ended = pressKey(startSimulation(main), '1', ctxFor([main]));
    expect(pressKey(ended, '1', ctxFor([main]))).toBe(ended);
  });
});
