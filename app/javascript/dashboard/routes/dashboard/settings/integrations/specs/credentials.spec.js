import {
  CREDENTIAL_ROUTE,
  credentialGroup,
  credentialItems,
  credentialRoute,
  credentialState,
  findCredential,
} from '../credentials';

const data = {
  provider_status: {
    providers: [
      { id: 'openai', key_present: true, key_hint: 'T3ST' },
      { id: 'gemini', key_present: false, key_hint: 'OLD1' },
    ],
  },
  voice: {
    providers: [
      { id: 'inworld', key_present: true, key_hint: '1111', enabled: false },
    ],
  },
  web_search: {
    providers: [{ id: 'serper', key_present: true, key_hint: '3333' }],
  },
};

describe('credentials', () => {
  it('knows the three groups of keys and nothing else', () => {
    expect(credentialGroup('ai').id).toBe('ai');
    expect(credentialGroup('voice').id).toBe('voice');
    expect(credentialGroup('web_search').id).toBe('web_search');
    expect(credentialGroup('meta')).toBeNull();
  });

  it('opens the key page of a service, or the page it already had', () => {
    expect(credentialRoute('ai', 'openai')).toEqual({
      name: CREDENTIAL_ROUTE,
      params: { group: 'ai', service: 'openai' },
    });
    expect(credentialRoute('web_search', 'serper')).toEqual({
      name: 'settings_integrations_serper',
      params: {},
    });
  });

  it('tells a saved key, a turned off key and a missing key apart', () => {
    expect(credentialState({ key_present: true })).toBe('configured');
    expect(credentialState({ key_present: true, enabled: true })).toBe(
      'configured'
    );
    expect(credentialState({ key_present: true, enabled: false })).toBe('off');
    expect(credentialState({ key_present: false })).toBe('missing');
    expect(credentialState(null)).toBe('missing');
  });

  it('lists each service with its status and only the end of its key', () => {
    expect(credentialItems(data, 'ai')).toEqual([
      expect.objectContaining({
        id: 'openai',
        group: 'ai',
        state: 'configured',
        hint: 'T3ST',
      }),
      expect.objectContaining({ id: 'gemini', state: 'missing', hint: null }),
    ]);
    expect(credentialItems(data, 'voice')[0]).toMatchObject({
      id: 'inworld',
      state: 'off',
      hint: '1111',
    });
    expect(credentialItems(data, 'web_search')[0].icon).toBe('i-lucide-search');
  });

  it('lists nothing for an unknown group or a missing answer', () => {
    expect(credentialItems(data, 'meta')).toEqual([]);
    expect(credentialItems(null, 'ai')).toEqual([]);
  });

  it('finds one service of a group', () => {
    expect(findCredential(data, 'voice', 'inworld')).toMatchObject({
      id: 'inworld',
    });
    expect(findCredential(data, 'voice', 'openai')).toBeNull();
    expect(findCredential(data, 'meta', 'openai')).toBeNull();
  });
});
