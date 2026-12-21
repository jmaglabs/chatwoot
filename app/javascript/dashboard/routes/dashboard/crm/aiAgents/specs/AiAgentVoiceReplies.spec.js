import { flushPromises, mount } from '@vue/test-utils';
import AiAgentVoiceReplies from '../components/AiAgentVoiceReplies.vue';
import CrmAiAPI from 'dashboard/api/crmAi';
import {
  buildConfig,
  emptyAgent,
  formFromAgent,
  readyVoiceProviders,
} from '../helpers';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      [key, ...Object.values(params || {})].filter(Boolean).join(' | '),
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: { getVoices: vi.fn(), voiceSample: vi.fn() },
}));

// Fictional data only: no voice service is called and no real key is used.
const voiceService = (id, ready = true) => ({
  id,
  own_key: id === 'elevenlabs',
  key_present: ready,
  enabled: ready,
  ready,
});
const aiSettings = (providers = [voiceService('elevenlabs')]) => ({
  settings: {},
  provider_status: { providers: [] },
  voice: { providers },
});
const VOICES = [
  { id: 'voz-ficticia-1', name: 'Ana', description: 'calma' },
  { id: 'voz-ficticia-2', name: 'Bruno', description: null },
];

const mountField = (form, settings = aiSettings(), agentId = 7) =>
  mount(AiAgentVoiceReplies, {
    props: { modelValue: form, aiSettings: settings, agentId },
    global: { stubs: { 'router-link': { template: '<a><slot /></a>' } } },
  });
const id = name => `[data-testid="${name}"]`;
const has = (wrapper, name) => wrapper.find(id(name)).exists();
const optionValues = select =>
  select.findAll('option').map(option => option.element.value);

describe('Respostas em áudio of one agent', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getVoices.mockResolvedValue({
      data: { voices: VOICES, error_code: null },
    });
  });

  it('starts off, with nothing else to choose and no call to the service', async () => {
    const wrapper = mountField({ ...emptyAgent() });
    await flushPromises();
    const labels = wrapper
      .findAll('[role="radiogroup"] label')
      .map(label => label.text());
    expect(labels).toEqual([
      'CRM_AI_AGENTS.VOICE.MODES.OFF',
      'CRM_AI_AGENTS.VOICE.MODES.WHEN_AUDIO',
      'CRM_AI_AGENTS.VOICE.MODES.ALWAYS',
    ]);
    expect(
      wrapper.get(`${id('ai-agent-voice-off')} input`).element.checked
    ).toBe(true);
    expect(has(wrapper, 'ai-agent-voice-provider')).toBe(false);
    expect(has(wrapper, 'ai-agent-voice-problem')).toBe(false);
    expect(CrmAiAPI.getVoices).not.toHaveBeenCalled();
  });

  it('turning it on picks the service with a key and its first voice', async () => {
    const form = { ...emptyAgent() };
    const wrapper = mountField(form);
    await wrapper
      .get(`${id('ai-agent-voice-when_audio')} input`)
      .setValue(true);
    await flushPromises();

    expect(form.voice_reply).toBe('when_audio');
    expect(form.voice_provider).toBe('elevenlabs');
    expect(CrmAiAPI.getVoices).toHaveBeenCalledWith('elevenlabs');
    expect(form.voice_id).toBe('voz-ficticia-1');
    expect(optionValues(wrapper.get(id('ai-agent-voice-id')))).toEqual([
      '',
      'voz-ficticia-1',
      'voz-ficticia-2',
    ]);
    expect(wrapper.get(id('ai-agent-voice-chosen')).text()).toBe('Ana · calma');
    expect(wrapper.get(id('ai-agent-voice-notes')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.CHANNELS'
    );
    expect(has(wrapper, 'ai-agent-voice-openai-shutdown')).toBe(false);
  });

  it('lists only the services with a key and keeps OpenAI on its default voice', async () => {
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
      voice_id: 'voz-ficticia-2',
    };
    CrmAiAPI.getVoices.mockImplementation(provider =>
      Promise.resolve({
        data: {
          voices:
            provider === 'openai'
              ? [
                  { id: 'alloy', name: 'Alloy' },
                  { id: 'coral', name: 'Coral' },
                ]
              : VOICES,
          error_code: null,
        },
      })
    );
    const wrapper = mountField(
      form,
      aiSettings([voiceService('elevenlabs'), voiceService('openai')])
    );
    await flushPromises();
    const provider = wrapper.get(id('ai-agent-voice-provider'));
    expect(optionValues(provider)).toEqual(['', 'elevenlabs', 'openai']);
    expect(form.voice_id).toBe('voz-ficticia-2');

    await provider.setValue('openai');
    await flushPromises();
    expect(form.voice_id).toBe('');
    expect(wrapper.get(id('ai-agent-voice-id')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.DEFAULT_VOICE | Coral'
    );
    expect(has(wrapper, 'ai-agent-voice-openai-shutdown')).toBe(true);
  });

  it('warns with a link when no service has a key, and still lets it be saved', async () => {
    const form = { ...emptyAgent(), voice_reply: 'when_audio' };
    const wrapper = mountField(
      form,
      aiSettings([
        voiceService('elevenlabs', false),
        voiceService('openai', false),
      ])
    );
    await flushPromises();
    expect(wrapper.get(id('ai-agent-voice-problem')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.NO_PROVIDER'
    );
    expect(has(wrapper, 'ai-agent-voice-link')).toBe(true);
    expect(has(wrapper, 'ai-agent-voice-provider')).toBe(false);
    expect(CrmAiAPI.getVoices).not.toHaveBeenCalled();
    expect(buildConfig({ ...form, name: 'Luna' }).voice_reply).toBe(
      'when_audio'
    );
  });

  it('keeps a saved service that lost its key visible and marked', async () => {
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
      voice_id: 'voz-ficticia-1',
    };
    const wrapper = mountField(
      form,
      aiSettings([voiceService('elevenlabs', false), voiceService('openai')])
    );
    await flushPromises();
    expect(wrapper.get(id('ai-agent-voice-problem')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.PROVIDER_LOST'
    );
    const saved = wrapper
      .get(id('ai-agent-voice-provider'))
      .findAll('option')
      .find(option => option.element.value === 'elevenlabs');
    expect(saved.text()).toBe('CRM_AI_AGENTS.VOICE.PROVIDER_OFF | ElevenLabs');
    expect(saved.element.disabled).toBe(true);
    expect(form.voice_provider).toBe('elevenlabs');
    expect(CrmAiAPI.getVoices).not.toHaveBeenCalled();
  });

  it('shows why the voices did not load and tries again', async () => {
    CrmAiAPI.getVoices.mockResolvedValueOnce({
      data: { voices: [], error_code: 'invalid_key' },
    });
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
      voice_id: 'voz-antiga',
    };
    const wrapper = mountField(form);
    await flushPromises();
    expect(wrapper.get(id('ai-agent-voice-error')).text()).toContain(
      'CRM_AI.VOICE.ERRORS.INVALID_KEY'
    );

    await wrapper.get(id('ai-agent-voice-retry')).trigger('click');
    await flushPromises();
    expect(CrmAiAPI.getVoices).toHaveBeenCalledTimes(2);
    expect(has(wrapper, 'ai-agent-voice-error')).toBe(false);
    expect(wrapper.get(id('ai-agent-voice-id')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.SAVED_VOICE | voz-antiga'
    );
    expect(form.voice_id).toBe('voz-antiga');
  });

  it('plays a sample only when asked, with the chosen voice and speed', async () => {
    CrmAiAPI.voiceSample.mockResolvedValue({
      data: { ok: true, audio: 'T2dnUw==', content_type: 'audio/ogg' },
    });
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
      voice_id: 'voz-ficticia-1',
    };
    const wrapper = mountField(form);
    await flushPromises();
    expect(CrmAiAPI.voiceSample).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('CRM_AI_AGENTS.VOICE.SAMPLE_COST');

    await wrapper.get(id('ai-agent-voice-speed')).setValue('1.1');
    expect(form.voice_speed).toBe(1.1);
    await wrapper.get(id('ai-agent-voice-sample')).trigger('click');
    await flushPromises();
    expect(CrmAiAPI.voiceSample).toHaveBeenCalledWith({
      agentId: 7,
      provider: 'elevenlabs',
      voiceId: 'voz-ficticia-1',
      speed: 1.1,
    });
    expect(wrapper.get(id('ai-agent-voice-player')).attributes('src')).toBe(
      'data:audio/ogg;base64,T2dnUw=='
    );

    CrmAiAPI.voiceSample.mockResolvedValue({
      data: { ok: false, error_code: 'voice_no_credits' },
    });
    await wrapper.get(id('ai-agent-voice-sample')).trigger('click');
    await flushPromises();
    expect(wrapper.get(id('ai-agent-voice-sample-error')).text()).toContain(
      'CRM_AI.VOICE.ERRORS.NO_CREDITS'
    );
  });

  it('asks to save a new agent before a sample', async () => {
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
      voice_id: 'voz-ficticia-1',
    };
    const wrapper = mountField(form, aiSettings(), null);
    await flushPromises();
    expect(wrapper.get(id('ai-agent-voice-sample')).element.disabled).toBe(
      true
    );
    expect(wrapper.text()).toContain('CRM_AI_AGENTS.VOICE.SAMPLE_SAVE_FIRST');
  });
});

describe('voice in the agent configuration', () => {
  it('saves off and normal speed as the defaults', () => {
    const config = buildConfig({ ...emptyAgent(), name: 'Luna' });
    expect(config).toMatchObject({
      voice_reply: 'off',
      voice_provider: null,
      voice_id: null,
      voice_speed: null,
    });
  });

  it('round-trips a saved voice and ignores an unknown mode', () => {
    const form = formFromAgent({
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'openai',
      voice_id: null,
      voice_speed: 0.9,
    });
    expect(form.voice_id).toBe('');
    expect(buildConfig(form)).toMatchObject({
      voice_reply: 'always',
      voice_provider: 'openai',
      voice_id: null,
      voice_speed: 0.9,
    });
    expect(formFromAgent({ name: 'Antigo' }).voice_speed).toBe(1);
    expect(buildConfig({ ...form, voice_reply: 'loud' }).voice_reply).toBe(
      'off'
    );
  });

  it('lists only the voice services that are ready', () => {
    expect(
      readyVoiceProviders(
        aiSettings([voiceService('elevenlabs', false), voiceService('openai')])
      )
    ).toEqual(['openai']);
    expect(readyVoiceProviders(null)).toEqual([]);
  });
});
