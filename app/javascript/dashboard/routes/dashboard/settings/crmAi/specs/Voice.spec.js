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
const elevenlabs = (overrides = {}) => ({
  id: 'elevenlabs',
  own_key: true,
  key_present: false,
  key_hint: null,
  key_updated_at: null,
  enabled: false,
  ready: false,
  ...overrides,
});
const openai = (ready = false) => ({
  id: 'openai',
  own_key: false,
  key_present: ready,
  enabled: ready,
  ready,
});
const mountSettings = (providers = [elevenlabs(), openai()]) =>
  mount(VoiceSettings, { props: { voice: { providers } } });
const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();

describe('Configurações da IA > Vozes', () => {
  beforeEach(() => vi.clearAllMocks());

  it('says no voice is ready, with a card for the ElevenLabs key and the OpenAI note', () => {
    const wrapper = mountSettings();
    expect(get(wrapper, 'ai-voice-status').text()).toBe(
      'CRM_AI.VOICE.STATUS_NONE'
    );
    expect(has(wrapper, 'ai-voice-elevenlabs')).toBe(true);
    expect(get(wrapper, 'ai-voice-openai').text()).toContain(
      'CRM_AI.VOICE.OPENAI_MISSING'
    );
    expect(has(wrapper, 'ai-voice-openai-shutdown')).toBe(true);
  });

  it('lists the ready services and that OpenAI uses the key of Provedores', () => {
    const wrapper = mountSettings([
      elevenlabs({
        key_present: true,
        key_hint: '0000',
        enabled: true,
        ready: true,
      }),
      openai(true),
    ]);
    expect(get(wrapper, 'ai-voice-status').text()).toBe(
      'CRM_AI.VOICE.STATUS_READY | ElevenLabs, OpenAI'
    );
    expect(get(wrapper, 'ai-voice-openai').text()).toContain(
      'CRM_AI.VOICE.OPENAI_READY'
    );
    expect(get(wrapper, 'ai-voice-saved-key').text()).toContain('0000');
    expect(wrapper.text()).not.toContain(FAKE_KEY);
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
