import { flushPromises, mount } from '@vue/test-utils';
import AiAgentVoiceReplies from '../components/AiAgentVoiceReplies.vue';
import CrmAiAPI from 'dashboard/api/crmAi';
import {
  buildConfig,
  emptyAgent,
  formFromAgent,
  readyVoiceProviders,
} from '../helpers';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      [key, ...Object.values(params || {})].filter(Boolean).join(' | '),
    locale: { value: 'pt_BR' },
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: { getVoices: vi.fn(), voiceSample: vi.fn() },
}));

// Fictional data only: no voice service is called and no real key is used.
const DEFAULT_VOICES = { deepgram: 'flux-bianca-pt' };
const voiceService = (id, ready = true, overrides = {}) => ({
  id,
  default_voice: DEFAULT_VOICES[id] || null,
  speed: true,
  key_present: ready,
  enabled: ready,
  ready,
  ...overrides,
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
    global: {
      stubs: {
        // The link says which tab of Configurações da IA it opens.
        'router-link': {
          props: ['to'],
          template:
            '<a :data-name="to.name" :data-tab="to.query?.tab"><slot /></a>',
        },
      },
    },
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
  });

  it('lists only the services with a key and keeps Deepgram on its default voice', async () => {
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
            provider === 'deepgram'
              ? [
                  { id: 'flux-bianca-pt', name: 'Bianca' },
                  { id: 'flux-bruno-pt', name: 'Bruno' },
                ]
              : VOICES,
          error_code: null,
        },
      })
    );
    const wrapper = mountField(
      form,
      aiSettings([
        voiceService('elevenlabs'),
        voiceService('inworld', false),
        voiceService('deepgram'),
      ])
    );
    await flushPromises();
    const provider = wrapper.get(id('ai-agent-voice-provider'));
    expect(optionValues(provider)).toEqual(['', 'elevenlabs', 'deepgram']);
    expect(form.voice_id).toBe('voz-ficticia-2');

    await provider.setValue('deepgram');
    await flushPromises();
    expect(form.voice_id).toBe('');
    expect(wrapper.get(id('ai-agent-voice-id')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.DEFAULT_VOICE | Bianca'
    );
    expect(has(wrapper, 'ai-agent-voice-speed')).toBe(true);
  });

  it('hides the speed of a service that has none and clears it', async () => {
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
      voice_id: 'voz-ficticia-1',
      voice_speed: 1.1,
    };
    const wrapper = mountField(
      form,
      aiSettings([
        voiceService('elevenlabs'),
        voiceService('inworld', true, { speed: false }),
      ])
    );
    await flushPromises();
    expect(has(wrapper, 'ai-agent-voice-speed')).toBe(true);

    await wrapper.get(id('ai-agent-voice-provider')).setValue('inworld');
    await flushPromises();
    expect(has(wrapper, 'ai-agent-voice-speed')).toBe(false);
    expect(form.voice_speed).toBe(null);
    expect(form.voice_id).toBe('voz-ficticia-1');
  });

  it('groups the OpenRouter voices by model, with the price, and hides the speed of v4', async () => {
    CrmAiAPI.getVoices.mockResolvedValue({
      data: {
        error_code: null,
        voices: [
          {
            id: 'eleven-v4-turbo--george',
            name: 'George',
            description: 'Eleven v4 Turbo',
            group: 'Eleven v4 Turbo',
            price_per_thousand: 0.04,
            speed: false,
          },
          {
            id: 'eleven-v3--sarah',
            name: 'Sarah',
            description: 'Eleven v3',
            group: 'Eleven v3',
            price_per_thousand: 0.08,
            speed: true,
          },
        ],
      },
    });
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'openrouter',
      voice_id: 'eleven-v3--sarah',
      voice_speed: 1.1,
    };
    const wrapper = mountField(form, aiSettings([voiceService('openrouter')]));
    await flushPromises();

    expect(CrmAiAPI.getVoices).toHaveBeenCalledWith('openrouter');
    const groups = wrapper.findAll(id('ai-agent-voice-group'));
    expect(groups.map(group => group.attributes('label'))).toEqual([
      'CRM_AI_AGENTS.VOICE.VOICE_GROUP | Eleven v4 Turbo | 0,04',
      'CRM_AI_AGENTS.VOICE.VOICE_GROUP | Eleven v3 | 0,08',
    ]);
    expect(optionValues(groups[0])).toEqual(['eleven-v4-turbo--george']);
    expect(wrapper.get(id('ai-agent-voice-chosen')).text()).toBe(
      'Sarah · CRM_AI_AGENTS.VOICE.VOICE_GROUP | Eleven v3 | 0,08'
    );
    expect(wrapper.get(id('ai-agent-voice-mp3')).text()).toBe(
      'CRM_AI_AGENTS.VOICE.MP3_NOTE'
    );
    expect(has(wrapper, 'ai-agent-voice-speed')).toBe(true);

    await wrapper
      .get(id('ai-agent-voice-id'))
      .setValue('eleven-v4-turbo--george');
    expect(has(wrapper, 'ai-agent-voice-speed')).toBe(false);
  });

  it('keeps the voices of a service with one model out of groups', async () => {
    const form = {
      ...emptyAgent(),
      voice_reply: 'always',
      voice_provider: 'elevenlabs',
    };
    const wrapper = mountField(form);
    await flushPromises();
    expect(has(wrapper, 'ai-agent-voice-group')).toBe(false);
    expect(has(wrapper, 'ai-agent-voice-mp3')).toBe(false);
    expect(optionValues(wrapper.get(id('ai-agent-voice-id')))).toContain(
      'voz-ficticia-2'
    );
  });

  it('warns with a link when no service has a key, and still lets it be saved', async () => {
    const form = { ...emptyAgent(), voice_reply: 'when_audio' };
    const wrapper = mountField(
      form,
      aiSettings([
        voiceService('elevenlabs', false),
        voiceService('deepgram', false),
      ])
    );
    await flushPromises();
    expect(wrapper.get(id('ai-agent-voice-problem')).text()).toContain(
      'CRM_AI_AGENTS.VOICE.NO_PROVIDER'
    );
    expect(has(wrapper, 'ai-agent-voice-link')).toBe(true);
    expect(
      wrapper.get('[data-testid="ai-agent-voice-link"]').attributes()
    ).toMatchObject({
      'data-name': 'settings_ai',
      'data-tab': 'voice',
    });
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
      aiSettings([voiceService('elevenlabs', false), voiceService('deepgram')])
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
      voice_provider: 'deepgram',
      voice_id: null,
      voice_speed: 0.9,
    });
    expect(form.voice_id).toBe('');
    expect(buildConfig(form)).toMatchObject({
      voice_reply: 'always',
      voice_provider: 'deepgram',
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
        aiSettings([voiceService('elevenlabs', false), voiceService('inworld')])
      )
    ).toEqual(['inworld']);
    expect(readyVoiceProviders(null)).toEqual([]);
  });
});
