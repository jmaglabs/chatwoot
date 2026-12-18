import {
  aiErrorLabel,
  centsToInput,
  formatCents,
  parseMoneyToCents,
  providerName,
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
    expect(formatCents(0.162, 'en', { maxDigits: 4 })).toBe('R$0.0016');
  });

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
