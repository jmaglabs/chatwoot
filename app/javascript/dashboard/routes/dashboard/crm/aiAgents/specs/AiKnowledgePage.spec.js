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
  default: {
    name: 'CrmCompanyMemory',
    props: ['search', 'subject', 'showHeading'],
    emits: ['subjects'],
    template: '<section data-testid="memory-stub" />',
  },
}));
vi.mock('../components/CrmKnowledgeBase.vue', () => ({
  default: {
    name: 'CrmKnowledgeBase',
    props: ['search', 'subject', 'showHeading'],
    emits: ['subjects'],
    template: '<section data-testid="knowledge-stub" />',
  },
}));
vi.mock('../components/CrmKnowledgeSuggestions.vue', () => ({
  default: {
    name: 'CrmKnowledgeSuggestions',
    emits: ['count'],
    template: '<section data-testid="suggestions-stub" />',
  },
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

  const stub = (wrapper, name) => wrapper.findComponent({ name });
  const has = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
  const help = wrapper =>
    wrapper.get('[data-testid="knowledge-tab-help"]').text();
  const filters = wrapper =>
    wrapper.findAll('[data-testid^="knowledge-filter-"]').map(button =>
      button
        .findAll('span')
        .map(part => part.text())
        .join(' ')
    );

  it('shows everything by default, with what waits in the tab name', async () => {
    const wrapper = await mountPage();
    stub(wrapper, 'CrmKnowledgeSuggestions').vm.$emit('count', 3);
    await flushPromises();

    expect(tabButtons(wrapper).map(button => button.text())).toEqual([
      'Everything',
      'Knowledge base',
      'Company memory',
      'To approve (3)',
    ]);
    expect(selected(wrapper)).toEqual(['true', 'false', 'false', 'false']);
    // A link to this same page skips the route guard: the page fills ?aba=.
    expect(router.replace).toHaveBeenCalledWith({ query: { aba: 'tudo' } });
    expect(has(wrapper, 'knowledge-stub')).toBe(true);
    expect(has(wrapper, 'memory-stub')).toBe(true);
    expect(stub(wrapper, 'CrmKnowledgeBase').props('showHeading')).toBe(true);
    expect(wrapper.get('[data-testid="suggestions-stub"]').isVisible()).toBe(
      false
    );
  });

  it('opens one part from the address', async () => {
    route.query = { aba: 'memoria' };
    const wrapper = await mountPage();

    expect(selected(wrapper)).toEqual(['false', 'false', 'true', 'false']);
    expect(router.replace).not.toHaveBeenCalled();
    expect(has(wrapper, 'memory-stub')).toBe(true);
    expect(has(wrapper, 'knowledge-stub')).toBe(false);
    expect(help(wrapper)).toContain('every reply');

    route.query = { aba: 'base' };
    await flushPromises();
    expect(help(wrapper)).toContain('price list');
    expect(has(wrapper, 'memory-stub')).toBe(false);
  });

  it('keeps the suggestions for the tab that approves them', async () => {
    route.query = { aba: 'aprovar' };
    const wrapper = await mountPage();

    expect(wrapper.get('[data-testid="suggestions-stub"]').isVisible()).toBe(
      true
    );
    expect(has(wrapper, 'knowledge-stub')).toBe(false);
    expect(has(wrapper, 'memory-stub')).toBe(false);
    expect(has(wrapper, 'knowledge-search')).toBe(false);
  });

  it('adds the subjects of both parts and hands the filter to them', async () => {
    const wrapper = await mountPage();
    stub(wrapper, 'CrmKnowledgeBase').vm.$emit('subjects', {
      sales: 2,
      none: 1,
    });
    stub(wrapper, 'CrmCompanyMemory').vm.$emit('subjects', { sales: 1 });
    await flushPromises();

    expect(filters(wrapper)).toEqual(['All 4', 'Sales 3', 'No subject 1']);

    await wrapper
      .get('[data-testid="knowledge-filter-sales"]')
      .trigger('click');
    await wrapper
      .get('input[data-testid="knowledge-search"]')
      .setValue('frete');
    ['CrmKnowledgeBase', 'CrmCompanyMemory'].forEach(name => {
      expect(stub(wrapper, name).props()).toMatchObject({
        subject: 'sales',
        search: 'frete',
      });
    });

    // On one part only, its own numbers count.
    route.query = { aba: 'memoria' };
    await flushPromises();
    expect(filters(wrapper)).toEqual(['All 1', 'Sales 1']);
  });

  it('keeps the chosen tab in the address', async () => {
    route.query = { aba: 'base', outro: '1' };
    const wrapper = await mountPage();

    await tabButtons(wrapper)[2].trigger('click');
    // A new history step: Back returns to the other tab.
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'memoria', outro: '1' },
    });
    expect(router.replace).not.toHaveBeenCalled();

    route.query = { aba: 'memoria' };
    await flushPromises();
    expect(has(wrapper, 'memory-stub')).toBe(true);

    router.push.mockClear();
    await tabButtons(wrapper)[2].trigger('click');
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
