import {
  aiErrorLabel,
  centsToInput,
  choiceProviders,
  choiceReady,
  formatCents,
  formatUsd,
  keyLabel,
  ownKeyId,
  parseMoneyToCents,
  parseUsdToCents,
  providerName,
  resolvedChoice,
  usageLevel,
} from '../helpers';

describe('CRM AI money helpers', () => {
  it.each([
    ['', null],
    ['  ', null],
    ['150', 15000],
    ['150,5', 15050],
    ['150.50', 15050],
    ['1.234,56', 123456],
    ['R$ 1.234,56', 123456],
    ['1.234.567', 123456700],
  ])('parses %j into %j cents', (value, cents) => {
    expect(parseMoneyToCents(value)).toBe(cents);
  });

  it.each(['abc', '-10', '1,234', '10.123'])('rejects %j', value => {
    expect(parseMoneyToCents(value)).toBeNaN();
  });

  it('formats cents for the input in each locale', () => {
    expect(centsToInput(15050, 'pt_BR')).toBe('150,50');
    expect(centsToInput(15050, 'en')).toBe('150.50');
    expect(centsToInput(null, 'en')).toBe('');
  });

  it('formats cents as reais', () => {
    expect(formatCents(15050, 'pt_BR')).toMatch(/R\$\s150,50/);
  });

  it.each([
    [1.59, 'US$ 0,0159'],
    [0.027, 'US$ 0,0003'],
    [0, 'US$ 0,00'],
    [50, 'US$ 0,50'],
    [99.99, 'US$ 0,9999'],
    [100, 'US$ 1,00'],
    [123.456, 'US$ 1,23'],
    [250000, 'US$ 2.500,00'],
  ])('formats %j cents as dollars', (cents, text) => {
    expect(formatUsd(cents, 'pt_BR').replace(/\s/g, ' ')).toBe(text);
  });

  it('formats dollars in English', () => {
    expect(formatUsd(1.59, 'en')).toBe('$0.0159');
  });

  it.each([
    ['', null],
    ['25', 2500],
    ['US$ 25,50', 2550],
    ['us$1.234,56', 123456],
    ['$25.00', 2500],
  ])('parses %j in dollars into %j cents', (value, cents) => {
    expect(parseUsdToCents(value)).toBe(cents);
  });

  it.each(['R$ 150,00', 'r$150', 'abc'])(
    'rejects %j in a field in dollars',
    value => {
      expect(parseUsdToCents(value)).toBeNaN();
    }
  );

  it('picks the bar level from the threshold', () => {
    expect(usageLevel(null, 80)).toBe('none');
    expect(usageLevel(79.9, 80)).toBe('ok');
    expect(usageLevel(80, 80)).toBe('alert');
    expect(usageLevel(100, 80)).toBe('over');
    expect(usageLevel(130, 80)).toBe('over');
  });
});

describe('providerName', () => {
  it('names the known providers and shows others as they come', () => {
    expect(providerName('openai')).toBe('OpenAI');
    expect(providerName('openrouter')).toBe('OpenRouter');
    expect(providerName('outro')).toBe('outro');
    expect(providerName(null)).toBe('');
  });
});

describe('aiErrorLabel', () => {
  const t = key => key;

  it.each([
    ['unauthorized', 'CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED'],
    ['provider_missing', 'CRM_AI.USAGE.ERROR_CODE.PROVIDER_MISSING'],
    ['endpoint_blocked', 'CRM_AI.USAGE.ERROR_CODE.ENDPOINT_BLOCKED'],
    ['no_budget', 'CRM_AI.USAGE.ERROR_CODE.NO_BUDGET'],
  ])('labels %s', (code, label) => {
    expect(aiErrorLabel(t, code)).toBe(label);
  });

  it('falls back to a generic label for unknown codes', () => {
    expect(aiErrorLabel(t, 'something_new')).toBe(
      'CRM_AI.USAGE.ERROR_CODE.OTHER'
    );
    expect(aiErrorLabel(t, undefined)).toBe('');
  });
});

describe('main AI of the account', () => {
  const settings = (chain, ready = chain.length > 0) => ({
    settings: { ai_chain: chain },
    account_ai: { ready },
    provider_status: { providers: [{ id: 'openai', key_present: false }] },
  });
  const MAIN = { provider: 'gemini', key_id: 4, model: 'gemini-3.5-flash' };

  it('comes before the providers, ready only with a main one', () => {
    const providers = choiceProviders(settings([MAIN]));
    expect(providers.map(item => item.id)).toEqual(['account', 'openai']);
    expect(choiceReady(providers, 'account')).toBe(true);
    expect(choiceReady(providers, 'openai')).toBe(true);
    expect(choiceReady(choiceProviders(settings([])), 'openai')).toBe(false);
    expect(choiceProviders(null)).toBe(null);
  });

  it('answers with the provider and model of the main one', () => {
    const providers = choiceProviders(settings([MAIN]));
    expect(resolvedChoice({ provider: 'account' }, providers)).toEqual({
      provider: 'gemini',
      model: 'gemini-3.5-flash',
    });
    const own = { provider: 'openai', model: 'gpt-6-sol' };
    expect(resolvedChoice(own, providers)).toBe(own);
  });

  it('finds which of the keys whoever chose the provider uses', () => {
    const provider = {
      id: 'openai',
      keys: [{ id: 1, enabled: false }, { id: 2 }, { id: 3 }],
    };
    expect(ownKeyId(provider, [])).toBe(2);
    expect(ownKeyId(provider, [{ provider: 'openai', key_id: 3 }])).toBe(3);
    expect(ownKeyId(provider, [{ provider: 'openai', key_id: 1 }])).toBe(2);
    expect(ownKeyId({ id: 'gemini', keys: [] }, [])).toBe(undefined);
  });

  it('labels a key by its name and its end', () => {
    expect(keyLabel({ name: 'Reserva', key_hint: 'f4k3' })).toBe(
      'Reserva (••••f4k3)'
    );
    expect(keyLabel({ name: null, key_hint: 'f4k3' })).toBe('••••f4k3');
  });
});
