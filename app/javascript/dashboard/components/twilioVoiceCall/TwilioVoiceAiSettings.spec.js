import { flushPromises, mount } from '@vue/test-utils';
import InboxesAPI from 'dashboard/api/inboxes';
import TwilioVoiceAiSettings from './TwilioVoiceAiSettings.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));
const dispatch = vi.fn();
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
const alert = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: text => alert(text) }));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getAiAgents: vi.fn() },
}));

const inbox = {
  id: 12,
  ai_voice_settings: {
    voice: 'marin',
    greeting: '',
    max_seconds: 600,
    max_cost_cents: 200,
    take_message: false,
  },
};

const payload = (answeredBy, extra = {}) => ({
  data: {
    payload: {
      answered_by: answeredBy,
      agents: [{ id: 5, name: '[TESTE] Assistente' }],
      routers: [{ id: 8, name: '[TESTE] Recepção' }],
      ...extra,
    },
  },
});

const load = async () => {
  const wrapper = mount(TwilioVoiceAiSettings, {
    props: { inbox },
    global: { stubs: { TwilioVoiceAiBrowserTest: true } },
  });
  await flushPromises();
  return wrapper;
};
const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('TwilioVoiceAiSettings', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    dispatch.mockResolvedValue({});
  });

  it('shows the agent chosen in "Quem atende", with no switch nor agent picker of its own', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(payload({ type: 'agent', id: 5 }));
    const wrapper = await load();

    expect(InboxesAPI.getAiAgents).toHaveBeenCalledWith(12);
    expect(byTest(wrapper, 'twilio-voice-ai-who').text()).toContain(
      'TWILIO_VOICE_CALL.AI.WHO.CHOSEN {"name":"[TESTE] Assistente"}'
    );
    expect(byTest(wrapper, 'twilio-voice-ai-who-link').text()).toBe(
      'TWILIO_VOICE_CALL.AI.WHO.CHANGE'
    );
    expect(byTest(wrapper, 'twilio-voice-ai-enabled').exists()).toBe(false);
    expect(byTest(wrapper, 'twilio-voice-ai-agent').exists()).toBe(false);
  });

  it('shows the router chosen in "Quem atende"', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(
      payload({ type: 'router', id: 8 })
    );
    const wrapper = await load();

    expect(byTest(wrapper, 'twilio-voice-ai-who').text()).toContain(
      '[TESTE] Recepção'
    );
  });

  it('warns that calls ring the team with "Nenhum", with a link to choose an agent', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(payload(null));
    const wrapper = await load();

    const who = byTest(wrapper, 'twilio-voice-ai-who');
    expect(who.text()).toContain('TWILIO_VOICE_CALL.AI.WHO.NONE');
    expect(who.classes()).toContain('bg-n-amber-3');
    expect(byTest(wrapper, 'twilio-voice-ai-who-link').text()).toBe(
      'TWILIO_VOICE_CALL.AI.WHO.CHOOSE'
    );
  });

  it('only says where it is chosen when it cannot load who answers', async () => {
    InboxesAPI.getAiAgents.mockRejectedValue(new Error('forbidden'));
    const wrapper = await load();

    expect(byTest(wrapper, 'twilio-voice-ai-who').text()).toContain(
      'TWILIO_VOICE_CALL.AI.WHO.UNKNOWN'
    );
  });

  it('asks the page to open "Quem atende" from the link', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(payload(null));
    const wrapper = await load();

    await byTest(wrapper, 'twilio-voice-ai-who-link').trigger('click');
    expect(wrapper.emitted('openWhoAnswers')).toHaveLength(1);
  });

  it('saves only the voice settings, never whether the AI answers', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(payload(null));
    const wrapper = await load();

    await byTest(wrapper, 'twilio-voice-ai-form').trigger('submit');
    await flushPromises();

    const settings = dispatch.mock.calls[0][1].channel.ai_voice_settings;
    expect(settings).not.toHaveProperty('enabled');
    expect(settings).not.toHaveProperty('agent_id');
    expect(settings.voice).toBe('marin');
    expect(alert).toHaveBeenCalledWith('TWILIO_VOICE_CALL.AI.SAVED');
  });
});
