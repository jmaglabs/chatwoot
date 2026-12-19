import { assistantErrorKey, shouldOpenSetup } from '../helpers';

const memoryStorage = () => {
  const items = {};
  return {
    getItem: key => (key in items ? items[key] : null),
    setItem: (key, value) => {
      items[key] = String(value);
    },
  };
};

const pending = { id: 7, status: 'active', crm_setup: 'pending' };

describe('shouldOpenSetup', () => {
  it('opens once a day for an administrator landing on a pending account', () => {
    const storage = memoryStorage();
    const args = { account: pending, isAdmin: true, toName: 'home', storage };

    expect(shouldOpenSetup({ ...args, today: '2026-12-19' })).toBe(true);
    expect(shouldOpenSetup({ ...args, today: '2026-12-19' })).toBe(false);
    expect(shouldOpenSetup({ ...args, today: '2026-12-20' })).toBe(true);
  });

  it.each([
    ['an agent', { isAdmin: false }],
    ['another page', { toName: 'general_settings_index' }],
    ['a finished setup', { account: { ...pending, crm_setup: 'done' } }],
    ['a skipped setup', { account: { ...pending, crm_setup: 'skipped' } }],
    ['no setup needed', { account: { ...pending, crm_setup: 'not_needed' } }],
    ['a suspended account', { account: { ...pending, status: 'suspended' } }],
  ])('stays closed for %s', (_label, overrides) => {
    expect(
      shouldOpenSetup({
        account: pending,
        isAdmin: true,
        toName: 'home',
        storage: memoryStorage(),
        ...overrides,
      })
    ).toBe(false);
  });

  it('stays closed when the browser blocks storage', () => {
    const storage = {
      getItem: () => {
        throw new Error('blocked');
      },
    };

    expect(
      shouldOpenSetup({
        account: pending,
        isAdmin: true,
        toName: 'home',
        storage,
      })
    ).toBe(false);
  });
});

describe('assistantErrorKey', () => {
  it('explains each reason the AI gave up', () => {
    expect(assistantErrorKey({ reason: 'over_budget' })).toBe(
      'CRM_SETUP.ASSISTANT.ERRORS.OVER_BUDGET'
    );
    expect(assistantErrorKey({ reason: 'unauthorized' })).toBe(
      'CRM_SETUP.ASSISTANT.ERRORS.UNAUTHORIZED'
    );
    expect(assistantErrorKey({ reason: 'invalid_answer' })).toBe(
      'CRM_SETUP.ASSISTANT.ERRORS.INVALID_ANSWER'
    );
  });

  it('falls back to a generic message', () => {
    expect(assistantErrorKey({ error: 'invalid_messages' })).toBe(
      'CRM_SETUP.ASSISTANT.ERRORS.FAILED'
    );
    expect(assistantErrorKey(undefined)).toBe(
      'CRM_SETUP.ASSISTANT.ERRORS.FAILED'
    );
  });
});
