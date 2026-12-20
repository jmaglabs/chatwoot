import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiActivityPage from '../pages/AiActivityPage.vue';

// Real messages: also proves the tab names and help texts exist.
withFullI18n();
// The route is shared: an old page left mounted would react to it.
enableAutoUnmount(afterEach);

const route = reactive({ name: 'crm_ai_activity', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="tabs" /></header>',
  },
}));
vi.mock('../components/AiRunsList.vue', () => ({
  default: { template: '<section data-testid="runs-stub" />' },
}));
vi.mock('../components/AiBackgroundRunsList.vue', () => ({
  default: { template: '<section data-testid="background-stub" />' },
}));
vi.mock('../../../settings/crmAi/Index.vue', () => ({
  default: { template: '<section data-testid="costs-stub" />' },
}));

const mountPage = async () => {
  const wrapper = mount(AiActivityPage, {
    global: { stubs: { RouterLink: true, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};

const tabButtons = wrapper => wrapper.findAll('[role="tab"]');
const selected = wrapper =>
  tabButtons(wrapper).map(tab => tab.attributes('aria-selected'));
const shows = (wrapper, name) =>
  wrapper.find(`[data-testid="${name}"]`).exists();

describe('AI usage page', () => {
  beforeEach(() => {
    route.name = 'crm_ai_activity';
    route.query = {};
    router.replace.mockClear();
    router.push.mockClear();
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: { configured: true },
      },
    });
  });

  it('shows the three tabs and opens the runs by default', async () => {
    const wrapper = await mountPage();

    expect(wrapper.get('h1').text()).toBe('AI usage');
    expect(tabButtons(wrapper).map(button => button.text())).toEqual([
      'Runs',
      'Background',
      'Costs and usage',
    ]);
    expect(selected(wrapper)).toEqual(['true', 'false', 'false']);
    // A link to this same page skips the route guard: the page fills ?aba=.
    expect(router.replace).toHaveBeenCalledWith({
      query: { aba: 'execucoes' },
    });
    expect(shows(wrapper, 'runs-stub')).toBe(true);
    expect(shows(wrapper, 'costs-stub')).toBe(false);
    expect(wrapper.get('[data-testid="activity-tab-help"]').text()).toContain(
      'why it failed'
    );
  });

  it('opens the costs from the address', async () => {
    route.query = { aba: 'custos' };
    const wrapper = await mountPage();

    expect(selected(wrapper)).toEqual(['false', 'false', 'true']);
    expect(router.replace).not.toHaveBeenCalled();
    expect(shows(wrapper, 'costs-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(wrapper.get('[data-testid="activity-tab-help"]').text()).toContain(
      'monthly limit'
    );
  });

  it('opens the background work from the address', async () => {
    route.query = { aba: 'segundo-plano' };
    const wrapper = await mountPage();

    expect(selected(wrapper)).toEqual(['false', 'true', 'false']);
    expect(shows(wrapper, 'background-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(shows(wrapper, 'costs-stub')).toBe(false);
    expect(wrapper.get('[data-testid="activity-tab-help"]').text()).toContain(
      'daily reading of conversations'
    );
  });

  it('keeps the chosen tab and the run filters in the address', async () => {
    route.query = { aba: 'execucoes', failures: '1' };
    const wrapper = await mountPage();

    await tabButtons(wrapper)[2].trigger('click');
    // A new history step: Back returns to the other tab.
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'custos', failures: '1' },
    });
    expect(router.replace).not.toHaveBeenCalled();

    route.query = { aba: 'custos', failures: '1' };
    await flushPromises();
    expect(shows(wrapper, 'costs-stub')).toBe(true);

    router.push.mockClear();
    await tabButtons(wrapper)[2].trigger('click');
    expect(router.push).not.toHaveBeenCalled();
  });

  it('leaves the address alone while going to another page', async () => {
    route.query = { aba: 'custos' };
    await mountPage();

    route.name = 'crm_ai_knowledge';
    route.query = {};
    await flushPromises();
    expect(router.replace).not.toHaveBeenCalled();
    expect(router.push).not.toHaveBeenCalled();
  });
});
