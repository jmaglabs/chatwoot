import {
  CREDENTIAL_ROUTE,
  adsCredentials,
  metaTokenStatus,
  serviceName,
  credentialGroup,
  credentialItems,
  credentialRoute,
  credentialState,
  findCredential,
  sharedGroup,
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
    // OpenRouter serves IA and Voz with one key: one page, in IA.
    expect(credentialRoute('voice', 'openrouter')).toEqual({
      name: CREDENTIAL_ROUTE,
      params: { group: 'ai', service: 'openrouter' },
    });
    expect(sharedGroup('voice', 'openrouter')).toBe('ai');
    expect(sharedGroup('ai', 'openrouter')).toBeNull();
    expect(sharedGroup('voice', 'elevenlabs')).toBeNull();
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

  it('is refused only when every key of the provider is', () => {
    const refused = { id: 1, last_error_code: 'unauthorized' };
    const fine = { id: 2, last_error_code: null };
    expect(credentialState({ key_present: true, keys: [refused] })).toBe(
      'refused'
    );
    expect(credentialState({ key_present: true, keys: [refused, fine] })).toBe(
      'configured'
    );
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

  describe('ads', () => {
    const meta = (overrides = {}) => ({
      module_enabled: true,
      token_configured: true,
      token_hint: 'f4k3',
      token_status: 'ok',
      ...overrides,
    });

    it('turns the Meta token and the Google login into one group', () => {
      const ads = adsCredentials({
        meta: meta(),
        google: { connected: true, token_status: 'ok' },
      });
      expect(credentialItems(ads, 'ads')).toEqual([
        expect.objectContaining({
          id: 'meta',
          name: 'Meta',
          state: 'configured',
          hint: 'f4k3',
          login: false,
        }),
        expect.objectContaining({
          id: 'google_ads',
          name: 'Google Ads',
          state: 'configured',
          hint: null,
          login: true,
        }),
      ]);
    });

    it('leaves out what was not loaded', () => {
      expect(adsCredentials().ads.providers).toEqual([]);
      expect(
        adsCredentials({ meta: meta({ token_configured: false }) }).ads
          .providers
      ).toEqual([expect.objectContaining({ id: 'meta', key_present: false })]);
    });

    it('marks a token or a login refused by the service', () => {
      const ads = adsCredentials({
        meta: meta({ token_status: 'invalid' }),
        google: { connected: true, token_status: 'invalid' },
      });
      expect(credentialItems(ads, 'ads').map(item => item.state)).toEqual([
        'refused',
        'refused',
      ]);
      expect(credentialState({ key_present: false, refused: true })).toBe(
        'missing'
      );
    });

    it('counts the Meta token as fine for the ads alone', () => {
      const adsOnly = meta({
        module_enabled: false,
        token_status: 'missing_permission',
        ads: { accounts: [] },
      });
      expect(metaTokenStatus(adsOnly)).toBe('ok');
      expect(metaTokenStatus({ ...adsOnly, module_enabled: true })).toBe(
        'missing_permission'
      );
      expect(metaTokenStatus(null)).toBe('missing');
    });

    it('opens the card of each ads service and names it', () => {
      expect(credentialGroup('ads').id).toBe('ads');
      expect(credentialRoute('ads', 'meta')).toEqual({
        name: CREDENTIAL_ROUTE,
        params: { group: 'ads', service: 'meta' },
      });
      expect(serviceName('google_ads')).toBe('Google Ads');
      expect(serviceName('openai')).toBe('OpenAI');
    });
  });
});
