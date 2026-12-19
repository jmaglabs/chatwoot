import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiKnowledgePage from '../pages/AiKnowledgePage.vue';

// Real messages: also proves the tab names and help texts exist.
withFullI18n();
// The route is shared: an old page left mounted would react to it.
enableAutoUnmount(afterEach);

const route = reactive({ name: 'crm_ai_knowledge', query: {} });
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
vi.mock('../components/CrmCompanyMemory.vue', () => ({
  default: { template: '<section data-testid="memory-stub" />' },
}));
vi.mock('../components/CrmKnowledgeBase.vue', () => ({
  default: { template: '<section data-testid="knowledge-stub" />' },
}));

const mountPage = async () => {
  const wrapper = mount(AiKnowledgePage, {
    global: { stubs: { RouterLink: true, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};

const tabButtons = wrapper => wrapper.findAll('[role="tab"]');
const selected = wrapper =>
  tabButtons(wrapper).map(tab => tab.attributes('aria-selected'));

describe('AI knowledge page', () => {
  beforeEach(() => {
    route.name = 'crm_ai_knowledge';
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

  it('shows both tabs and opens the knowledge base by default', async () => {
    const wrapper = await mountPage();

    expect(tabButtons(wrapper).map(button => button.text())).toEqual([
      'Knowledge base',
      'Company memory',
    ]);
    expect(selected(wrapper)).toEqual(['true', 'false']);
    // A link to this same page skips the route guard: the page fills ?aba=.
    expect(router.replace).toHaveBeenCalledWith({ query: { aba: 'base' } });
    expect(wrapper.find('[data-testid="knowledge-stub"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="memory-stub"]').exists()).toBe(false);
    expect(wrapper.get('[data-testid="knowledge-tab-help"]').text()).toContain(
      'price list'
    );
  });

  it('opens the company memory from the address', async () => {
    route.query = { aba: 'memoria' };
    const wrapper = await mountPage();

    expect(selected(wrapper)).toEqual(['false', 'true']);
    expect(router.replace).not.toHaveBeenCalled();
    expect(wrapper.find('[data-testid="memory-stub"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="knowledge-stub"]').exists()).toBe(false);
    expect(wrapper.get('[data-testid="knowledge-tab-help"]').text()).toContain(
      'every reply'
    );
  });

  it('keeps the chosen tab in the address', async () => {
    route.query = { aba: 'base', outro: '1' };
    const wrapper = await mountPage();

    await tabButtons(wrapper)[1].trigger('click');
    // A new history step: Back returns to the other tab.
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'memoria', outro: '1' },
    });
    expect(router.replace).not.toHaveBeenCalled();

    route.query = { aba: 'memoria' };
    await flushPromises();
    expect(wrapper.find('[data-testid="memory-stub"]').exists()).toBe(true);

    router.push.mockClear();
    await tabButtons(wrapper)[1].trigger('click');
    expect(router.push).not.toHaveBeenCalled();
  });

  it('leaves the address alone while going to another page', async () => {
    route.query = { aba: 'memoria' };
    await mountPage();

    route.name = 'crm_ai_usage';
    route.query = {};
    await flushPromises();
    expect(router.replace).not.toHaveBeenCalled();
    expect(router.push).not.toHaveBeenCalled();
  });
});
