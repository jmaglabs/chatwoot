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
// What the page asks its parts to do.
const asked = vi.hoisted(() => ({
  openForm: vi.fn(),
  chooseFile: vi.fn(),
  loadBase: vi.fn(),
  loadMemory: vi.fn(),
  loadSuggestions: vi.fn(),
}));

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
    emits: ['subjects', 'summary'],
    methods: { load: asked.loadMemory },
    template: '<section data-testid="memory-stub" />',
  },
}));
vi.mock('../components/CrmKnowledgeBase.vue', () => ({
  default: {
    name: 'CrmKnowledgeBase',
    props: ['search', 'subject', 'showHeading'],
    emits: ['subjects', 'summary', 'chosen'],
    methods: {
      openForm: asked.openForm,
      chooseFile: asked.chooseFile,
      load: asked.loadBase,
    },
    template: '<section data-testid="knowledge-stub" />',
  },
}));
// The AI of the Cérebro has its own specs.
vi.mock('../../aiTeam/components/AiTeamBrainSetup.vue', () => ({
  default: {
    name: 'AiTeamBrainSetup',
    emits: ['changed'],
    template: '<section data-testid="brain-setup-stub" />',
  },
}));
vi.mock('../components/CrmKnowledgeSuggestions.vue', () => ({
  default: {
    name: 'CrmKnowledgeSuggestions',
    emits: ['count'],
    methods: { load: asked.loadSuggestions },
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
    Object.values(asked).forEach(mock => mock.mockClear());
    window.localStorage.clear();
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

  it('reads the suggestions again when the AI of the Cérebro changes', async () => {
    const wrapper = await mountPage();
    stub(wrapper, 'AiTeamBrainSetup').vm.$emit('changed');
    await flushPromises();
    expect(asked.loadSuggestions).toHaveBeenCalledWith({ quiet: true });
  });

  it('shows everything on the list, with what waits in the tab name', async () => {
    route.query = { visao: 'lista' };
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
    expect(router.replace).toHaveBeenCalledWith({
      query: { visao: 'lista', aba: 'tudo' },
    });
    expect(router.push).not.toHaveBeenCalled();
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
    // Only completed: the address now says the view too.
    expect(router.replace).toHaveBeenCalledWith({
      query: { aba: 'memoria', visao: 'lista' },
    });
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
    route.query = { visao: 'lista' };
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
    route.query = { aba: 'base', outro: '1', visao: 'lista' };
    const wrapper = await mountPage();

    await tabButtons(wrapper)[2].trigger('click');
    // A new history step: Back returns to the other tab.
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'memoria', outro: '1', visao: 'lista' },
    });
    expect(router.replace).not.toHaveBeenCalled();

    route.query = { aba: 'memoria', visao: 'lista' };
    await flushPromises();
    expect(has(wrapper, 'memory-stub')).toBe(true);

    router.push.mockClear();
    await tabButtons(wrapper)[2].trigger('click');
    expect(router.push).not.toHaveBeenCalled();
  });

  it('leaves the address alone while going to another page', async () => {
    route.query = { aba: 'memoria', visao: 'lista' };
    await mountPage();

    route.name = 'crm_ai_usage';
    route.query = {};
    await flushPromises();
    expect(router.replace).not.toHaveBeenCalled();
    expect(router.push).not.toHaveBeenCalled();
  });

  // What the two parts report once they have read their items.
  const feed = async (wrapper, { error = false } = {}) => {
    const base = stub(wrapper, 'CrmKnowledgeBase').vm;
    const memory = stub(wrapper, 'CrmCompanyMemory').vm;
    base.$emit('summary', {
      loading: false,
      error,
      texts: { sales: 2, none: 1 },
      files: { none: 3 },
    });
    memory.$emit('summary', { loading: false, error: false });
    memory.$emit('subjects', { sales: 1, none: 2 });
    stub(wrapper, 'CrmKnowledgeSuggestions').vm.$emit('count', 4);
    await flushPromises();
  };
  const click = async (wrapper, id) => {
    await wrapper.get(`[data-testid="${id}"]`).trigger('click');
    await flushPromises();
  };
  const listAt = aba => ({ query: { aba, visao: 'lista' } });

  it('opens on the map, with the parts mounted but out of sight', async () => {
    const wrapper = await mountPage();

    expect(tabButtons(wrapper)).toHaveLength(0);
    expect(has(wrapper, 'knowledge-tab-help')).toBe(false);
    expect(has(wrapper, 'knowledge-card-memory')).toBe(true);
    expect(has(wrapper, 'knowledge-card-teach')).toBe(true);
    ['knowledge-stub', 'memory-stub', 'suggestions-stub'].forEach(id => {
      expect(wrapper.get(`[data-testid="${id}"]`).isVisible()).toBe(false);
    });
    expect(
      wrapper.get('[data-testid="knowledge-view-mapa"]').attributes()
    ).toMatchObject({ 'aria-pressed': 'true' });
    // Nothing to draw until both parts answered.
    expect(has(wrapper, 'knowledge-map-canvas')).toBe(false);
  });

  it('draws one branch per subject and tells the unfiled ones apart', async () => {
    const wrapper = await mountPage();
    await feed(wrapper);

    expect(
      wrapper
        .findAll('[data-testid^="knowledge-map-branch-"]')
        .map(branch => branch.attributes('aria-label'))
    ).toEqual([
      'Sales: 3',
      'Texts: 1',
      'Files: 3',
      'Company memory: 2',
      'To approve: 4',
    ]);
    // What waits for approval is not part of the Brain yet.
    expect(
      wrapper
        .get('[data-testid="knowledge-map-center"]')
        .attributes('aria-label')
    ).toBe('Brain: 9');
    expect(
      wrapper.get('[data-testid="knowledge-card-memory"]').text()
    ).toContain('3 facts');
    expect(has(wrapper, 'knowledge-map-empty')).toBe(false);
  });

  it('opens the part of the list that a branch stands for', async () => {
    const wrapper = await mountPage();
    await feed(wrapper);
    const subjectHandedDown = () =>
      stub(wrapper, 'CrmKnowledgeBase').props('subject');

    await click(wrapper, 'knowledge-map-branch-sales');
    expect(router.push).toHaveBeenLastCalledWith(listAt('tudo'));
    expect(subjectHandedDown()).toBe('sales');

    await click(wrapper, 'knowledge-map-legend-texts');
    expect(router.push).toHaveBeenLastCalledWith(listAt('base'));
    expect(subjectHandedDown()).toBe('none');

    await click(wrapper, 'knowledge-map-branch-facts');
    expect(router.push).toHaveBeenLastCalledWith(listAt('memoria'));

    await click(wrapper, 'knowledge-map-branch-review');
    expect(router.push).toHaveBeenLastCalledWith(listAt('aprovar'));
    expect(subjectHandedDown()).toBe('');

    await click(wrapper, 'knowledge-map-center');
    expect(router.push).toHaveBeenLastCalledWith(listAt('tudo'));
  });

  it('leads from the cards to the memory and to teaching', async () => {
    const wrapper = await mountPage();
    await feed(wrapper);

    await click(wrapper, 'knowledge-card-memory-open');
    expect(router.push).toHaveBeenLastCalledWith(listAt('memoria'));

    await click(wrapper, 'knowledge-card-teach-text');
    expect(router.push).toHaveBeenLastCalledWith(listAt('base'));
    expect(asked.openForm).toHaveBeenCalledOnce();

    router.push.mockClear();
    await click(wrapper, 'knowledge-card-teach-file');
    expect(asked.chooseFile).toHaveBeenCalledOnce();
    // The list opens once a file was chosen.
    expect(router.push).not.toHaveBeenCalled();
    stub(wrapper, 'CrmKnowledgeBase').vm.$emit('chosen');
    expect(router.push).toHaveBeenLastCalledWith(listAt('base'));
  });

  it('draws a neuron per piece and searches the list down to one', async () => {
    const wrapper = await mountPage();
    stub(wrapper, 'CrmKnowledgeBase').vm.$emit('summary', {
      loading: false,
      error: false,
      texts: { sales: 1 },
      files: {},
      items: [
        {
          kind: 'text',
          id: 1,
          title: 'Delivery deadline',
          content: 'Five days.',
          subject: 'sales',
          active: true,
        },
      ],
    });
    const memory = stub(wrapper, 'CrmCompanyMemory').vm;
    memory.$emit('summary', {
      loading: false,
      error: false,
      items: [{ kind: 'fact', id: 1, title: '', content: 'Open on Friday.' }],
    });
    memory.$emit('subjects', { none: 1 });
    await flushPromises();
    const map = stub(wrapper, 'CrmKnowledgeMap');
    expect(map.props('items').map(({ key, branch }) => [key, branch])).toEqual([
      ['text-1', 'sales'],
      ['fact-1', 'facts'],
    ]);

    map.vm.$emit('open', map.props('items')[0]);
    await flushPromises();
    expect(router.push).toHaveBeenLastCalledWith(listAt('base'));
    expect(stub(wrapper, 'CrmKnowledgeBase').props('search')).toBe(
      'Delivery deadline'
    );

    map.vm.$emit('open', map.props('items')[1]);
    await flushPromises();
    expect(router.push).toHaveBeenLastCalledWith(listAt('memoria'));
    expect(stub(wrapper, 'CrmCompanyMemory').props('search')).toBe(
      'Open on Friday.'
    );
  });

  it('sends a file from the map without the subject seen before', async () => {
    const wrapper = await mountPage();
    await feed(wrapper);

    await click(wrapper, 'knowledge-map-branch-sales');
    route.query = { aba: 'tudo', visao: 'lista' };
    await flushPromises();
    route.query = { aba: 'tudo', visao: 'mapa' };
    await flushPromises();

    expect(stub(wrapper, 'CrmKnowledgeBase').props()).toMatchObject({
      subject: '',
      search: '',
    });
  });

  it('remembers the view the person chose', async () => {
    const wrapper = await mountPage();

    await click(wrapper, 'knowledge-view-lista');
    expect(router.push).toHaveBeenLastCalledWith({
      query: { visao: 'lista' },
    });
    expect(window.localStorage.getItem('crm_brain_view')).toBe('lista');
    expect(tabButtons(wrapper)).toHaveLength(4);
    wrapper.unmount();

    const again = await mountPage();
    expect(tabButtons(again)).toHaveLength(4);
    await click(again, 'knowledge-view-mapa');
    expect(window.localStorage.getItem('crm_brain_view')).toBe('mapa');
    expect(has(again, 'knowledge-card-teach')).toBe(true);
  });

  it('opens the list from a link to one part, keeping the choice', async () => {
    window.localStorage.setItem('crm_brain_view', 'mapa');
    route.query = { aba: 'memoria' };
    const wrapper = await mountPage();

    expect(tabButtons(wrapper)).toHaveLength(4);
    expect(window.localStorage.getItem('crm_brain_view')).toBe('mapa');
  });

  it('says when the map could not be read and tries again', async () => {
    const wrapper = await mountPage();
    await feed(wrapper, { error: true });

    expect(has(wrapper, 'knowledge-map-error')).toBe(true);
    expect(has(wrapper, 'knowledge-map-canvas')).toBe(false);
    await click(wrapper, 'knowledge-map-retry');
    expect(asked.loadBase).toHaveBeenCalledOnce();
    expect(asked.loadMemory).toHaveBeenCalledOnce();
  });
});
