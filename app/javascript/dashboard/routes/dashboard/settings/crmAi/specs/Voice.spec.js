import { mount, flushPromises } from '@vue/test-utils';
import VoiceSettings from '../VoiceSettings.vue';
import { voiceErrorLabel } from '../helpers';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      [key, ...Object.values(params || {})].filter(Boolean).join(' | '),
    locale: { value: 'pt_BR' },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    saveVoiceKey: vi.fn(),
    testVoiceConnection: vi.fn(),
    removeVoiceKey: vi.fn(),
  },
}));

// Fictional data only: no real key is ever typed here, and no service is called.
const FAKE_KEY = 'chave-ficticia-0000';
const service = (id, price, overrides = {}) => ({
  id,
  price_per_thousand: price,
  key_present: false,
  key_hint: null,
  key_updated_at: null,
  enabled: false,
  ready: false,
  ...overrides,
});
const elevenlabs = (overrides = {}) => service('elevenlabs', 0.08, overrides);
const inworld = (overrides = {}) => service('inworld', 0.02, overrides);
const deepgram = (overrides = {}) => service('deepgram', 0.045, overrides);
const mountSettings = (providers = [elevenlabs(), inworld(), deepgram()]) =>
  mount(VoiceSettings, { props: { voice: { providers } } });
const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const card = (wrapper, id) => get(wrapper, `ai-voice-${id}`);

describe('Configurações da IA > Vozes', () => {
  beforeEach(() => vi.clearAllMocks());

  it('says no voice is ready, with a card and the price of each service and no OpenAI', () => {
    const wrapper = mountSettings();
    expect(get(wrapper, 'ai-voice-status').text()).toBe(
      'CRM_AI.VOICE.STATUS_NONE'
    );
    expect(
      ['elevenlabs', 'inworld', 'deepgram'].map(id =>
        card(wrapper, id).get('[data-testid="ai-voice-price"]').text()
      )
    ).toEqual([
      'CRM_AI.VOICE.PRICE | 0,08',
      'CRM_AI.VOICE.PRICE | 0,02',
      'CRM_AI.VOICE.PRICE | 0,045',
    ]);
    expect(has(wrapper, 'ai-voice-openai')).toBe(false);
    expect(wrapper.text()).not.toContain('OPENAI');
  });

  it('lists the ready services and shows only the end of a saved key', () => {
    const wrapper = mountSettings([
      elevenlabs(),
      inworld({
        key_present: true,
        key_hint: '0000',
        enabled: true,
        ready: true,
      }),
      deepgram({
        key_present: true,
        key_hint: '1111',
        enabled: true,
        ready: true,
      }),
    ]);
    expect(get(wrapper, 'ai-voice-status').text()).toBe(
      'CRM_AI.VOICE.STATUS_READY | Inworld, Deepgram'
    );
    expect(card(wrapper, 'inworld').text()).toContain('0000');
    expect(card(wrapper, 'deepgram').text()).toContain('1111');
    expect(wrapper.text()).not.toContain(FAKE_KEY);
  });

  it('says where to create the key of each service', async () => {
    const wrapper = mountSettings();
    await card(wrapper, 'inworld')
      .get('[data-testid="ai-voice-add"]')
      .trigger('click');
    await card(wrapper, 'deepgram')
      .get('[data-testid="ai-voice-add"]')
      .trigger('click');
    expect(
      card(wrapper, 'inworld').get('[data-testid="ai-voice-key-where"]').text()
    ).toBe('CRM_AI.VOICE.KEY.WHERE.INWORLD');
    expect(
      card(wrapper, 'deepgram').get('[data-testid="ai-voice-key-where"]').text()
    ).toBe('CRM_AI.VOICE.KEY.WHERE.DEEPGRAM');
  });

  it('saves the Deepgram key in its own card', async () => {
    CrmAiAPI.saveVoiceKey.mockResolvedValue({ data: { voice: {} } });
    const wrapper = mountSettings();
    const deepgramCard = card(wrapper, 'deepgram');
    await deepgramCard.get('[data-testid="ai-voice-add"]').trigger('click');
    await deepgramCard
      .get('input[data-testid="ai-voice-key"]')
      .setValue(FAKE_KEY);
    await deepgramCard.get('[data-testid="ai-voice-form"]').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.saveVoiceKey).toHaveBeenCalledWith('deepgram', {
      api_key: FAKE_KEY,
    });
    expect(wrapper.html()).not.toContain(FAKE_KEY);
  });

  it('saves the ElevenLabs key and passes the new settings on, never showing it', async () => {
    const answer = { voice: { providers: [elevenlabs({ ready: true })] } };
    CrmAiAPI.saveVoiceKey.mockResolvedValue({ data: answer });
    const wrapper = mountSettings();
    await get(wrapper, 'ai-voice-add').trigger('click');
    await wrapper.get('input[data-testid="ai-voice-key"]').setValue(FAKE_KEY);
    await get(wrapper, 'ai-voice-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.saveVoiceKey).toHaveBeenCalledWith('elevenlabs', {
      api_key: FAKE_KEY,
    });
    expect(wrapper.emitted('updated')).toEqual([[answer]]);
    expect(has(wrapper, 'ai-voice-form')).toBe(false);
    expect(wrapper.html()).not.toContain(FAKE_KEY);
  });

  it('tests the typed key and says why it failed', async () => {
    CrmAiAPI.testVoiceConnection.mockResolvedValue({
      data: { ok: false, error_code: 'invalid_key' },
    });
    const wrapper = mountSettings();
    await get(wrapper, 'ai-voice-add').trigger('click');
    await wrapper.get('input[data-testid="ai-voice-key"]').setValue(FAKE_KEY);
    await get(wrapper, 'ai-voice-test').trigger('click');
    await flushPromises();

    expect(CrmAiAPI.testVoiceConnection).toHaveBeenCalledWith(
      'elevenlabs',
      FAKE_KEY
    );
    expect(get(wrapper, 'ai-voice-test-result').text()).toContain(
      'CRM_AI.VOICE.ERRORS.INVALID_KEY'
    );
  });
});

describe('voiceErrorLabel', () => {
  const t = key => key;
  it('names the codes of a voice service, with or without the voice_ prefix', () => {
    expect(voiceErrorLabel(t, 'no_credits')).toBe(
      'CRM_AI.VOICE.ERRORS.NO_CREDITS'
    );
    expect(voiceErrorLabel(t, 'voice_audio_format')).toBe(
      'CRM_AI.VOICE.ERRORS.AUDIO_FORMAT'
    );
    expect(voiceErrorLabel(t, 'voice_invalid')).toBe(
      'CRM_AI.VOICE.ERRORS.VOICE_INVALID'
    );
    expect(voiceErrorLabel(t, '')).toBe('');
  });
});
