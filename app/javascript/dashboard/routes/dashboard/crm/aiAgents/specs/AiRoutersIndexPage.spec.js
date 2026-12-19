import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmAiRoutersAPI from 'dashboard/api/crmAiRouters';
import AiRoutersIndexPage from '../pages/AiRoutersIndexPage.vue';

withFullI18n();

const mocks = vi.hoisted(() => ({ alert: vi.fn(), push: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiRouters', () => ({
  default: { get: vi.fn(), update: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: { template: '<header><slot name="actions" /></header>' },
}));

const router = (overrides = {}) => ({
  id: 2,
  name: 'Entrada',
  enabled: true,
  provider: 'openai',
  model: 'gpt-6-luna',
  provider_ready: true,
  fallback_agent_id: 3,
  fallback_agent_name: 'Luna',
  intents: [
    { id: 1, name: 'Vendas', agent_name: 'Luna' },
    { id: 2, name: 'Boletos', agent_name: 'Nina' },
    { id: 3, name: 'Notas', agent_name: 'Nina' },
  ],
  inboxes: [{ id: 7, name: 'Site', channel_type: 'Channel::WebWidget' }],
  ...overrides,
});

const id = name => `[data-testid="${name}"]`;
const mountPage = async (...routers) => {
  CrmAiRoutersAPI.get.mockResolvedValue({ data: { payload: routers } });
  const wrapper = mount(AiRoutersIndexPage, {
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

describe('Routers list', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: { configured: true },
      },
    });
  });

  it('shows each router with its inboxes, model, agents once and fallback', async () => {
    const wrapper = await mountPage(
      router(),
      router({
        id: 5,
        enabled: false,
        provider_ready: false,
        fallback_agent_name: 'Nina',
        intents: [],
        inboxes: [],
      })
    );
    const rows = wrapper.findAll(id('ai-router-row'));

    expect(rows[0].text()).toContain('Site (Website)');
    expect(rows[0].get(id('ai-router-model')).text()).toBe(
      'OpenAI · gpt-6-luna'
    );
    expect(rows[0].get(id('ai-router-agents')).text()).toBe(
      'Agents: Luna, Nina · Fallback: Luna'
    );
    expect(rows[0].find(id('ai-router-off')).exists()).toBe(false);
    expect(rows[1].find(id('ai-router-off')).exists()).toBe(true);
    expect(rows[1].find(id('ai-router-without-key')).exists()).toBe(true);
    expect(rows[1].get(id('ai-router-agents')).text()).toBe(
      'No intents yet · Fallback: Nina'
    );
    await rows[0].get('button:not([role=switch])').trigger('click');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_routers_edit',
      params: { routerId: 2 },
    });
  });

  it('shows why a router cannot be turned on', async () => {
    CrmAiRoutersAPI.update.mockRejectedValue({
      response: { data: { message: 'Escolha o agente reserva.' } },
    });
    const wrapper = await mountPage(router({ enabled: false }));
    await wrapper.get(id('ai-router-enabled')).trigger('click');
    await flushPromises();

    expect(CrmAiRoutersAPI.update).toHaveBeenCalledWith(2, { enabled: true });
    expect(mocks.alert).toHaveBeenCalledWith('Escolha o agente reserva.');
    expect(wrapper.find(id('ai-router-off')).exists()).toBe(true);
  });

  it('deletes only after confirming, saying that its inboxes stay without answers', async () => {
    CrmAiRoutersAPI.delete.mockResolvedValue({});
    const wrapper = await mountPage(router());
    await wrapper.get(id('ai-router-delete')).trigger('click');
    expect(CrmAiRoutersAPI.delete).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'Its inboxes will have no automatic answers.'
    );

    await wrapper.get(id('ai-router-confirm-delete')).trigger('click');
    await flushPromises();
    expect(CrmAiRoutersAPI.delete).toHaveBeenCalledWith(2);
    expect(wrapper.find(id('ai-routers-empty')).exists()).toBe(true);
  });
});
