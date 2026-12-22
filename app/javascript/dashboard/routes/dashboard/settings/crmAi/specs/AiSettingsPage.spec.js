import { reactive, nextTick } from 'vue';
import { mount, RouterLinkStub } from '@vue/test-utils';
import AiSettingsPage from '../AiSettingsPage.vue';
import crmAiRoutes from '../crmAi.routes';
import { aiSettingsTab } from '../helpers';

const { mounted } = vi.hoisted(() => ({ mounted: { count: 0 } }));
const PATH = '/app/accounts/2/settings/ai';
let currentRoute;

vi.mock('vue-router', () => ({ useRoute: () => currentRoute }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('../Provider.vue', () => ({
  default: {
    props: ['tab'],
    mounted() {
      mounted.count += 1;
    },
    template: '<section data-testid="provider-stub" :data-tab="tab" />',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><p>{{ description }}</p></header>',
  },
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template:
      '<div><div data-testid="header"><slot name="header" /></div><slot name="body" /></div>',
  },
}));

const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const linkTo = (wrapper, testId) =>
  get(wrapper, testId).findComponent(RouterLinkStub).props('to');

const mountPage = (query = {}) => {
  currentRoute = reactive({ path: PATH, query });
  return mount(AiSettingsPage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
};

describe('Settings > Configurações da IA', () => {
  beforeEach(() => {
    mounted.count = 0;
  });

  it('opens Geral and links to the costs', () => {
    const wrapper = mountPage();

    expect(wrapper.get('h1').text()).toBe('CRM_AI.SETTINGS_PAGE.TITLE');
    expect(get(wrapper, 'provider-stub').attributes('data-tab')).toBe(
      'general'
    );
    expect(linkTo(wrapper, 'ai-settings-costs')).toMatchObject({
      name: 'crm_ai_usage',
    });
    expect(
      get(wrapper, 'ai-settings-tab-general').attributes('aria-current')
    ).toBe('page');
  });

  it('has the five tabs in the header, each with its ?tab= address', () => {
    const wrapper = mountPage({ tab: 'web', other: '1' });
    const links = get(
      get(wrapper, 'header'),
      'ai-settings-tabs'
    ).findAllComponents(RouterLinkStub);

    expect(links.map(link => link.props('to').query.tab)).toEqual([
      'general',
      'agents',
      'team',
      'web',
      'voice',
    ]);
    expect(links[0].props('to')).toEqual({
      path: PATH,
      query: { tab: 'general', other: '1' },
    });
    expect(links.map(link => link.text())).toEqual([
      'CRM_AI.SETTINGS_PAGE.TABS.GENERAL',
      'CRM_AI.SETTINGS_PAGE.TABS.AGENTS',
      'CRM_AI.SETTINGS_PAGE.TABS.TEAM',
      'CRM_AI.SETTINGS_PAGE.TABS.WEB',
      'CRM_AI.SETTINGS_PAGE.TABS.VOICE',
    ]);
    expect(get(wrapper, 'ai-settings-tab-web').attributes('aria-current')).toBe(
      'page'
    );
    expect(
      get(wrapper, 'ai-settings-tab-general').attributes('aria-current')
    ).toBeUndefined();
  });

  it('changes tab with the address, without loading the page again', async () => {
    const wrapper = mountPage();
    currentRoute.query = { tab: 'voice' };
    await nextTick();

    expect(get(wrapper, 'provider-stub').attributes('data-tab')).toBe('voice');
    expect(mounted.count).toBe(1);
  });

  it('opens Geral for an unknown tab', () => {
    const wrapper = mountPage({ tab: 'privacy' });
    expect(get(wrapper, 'provider-stub').attributes('data-tab')).toBe(
      'general'
    );
    expect(aiSettingsTab({ tab: ['web'] })).toBe('general');
    expect(aiSettingsTab(undefined)).toBe('general');
  });

  it.each([
    ['agents', 'crm_ai_agents_index'],
    ['team', 'crm_ai_team_settings'],
    ['voice', 'settings_inbox_list'],
  ])('tab %s points to where the rest lives', (tab, name) => {
    const wrapper = mountPage({ tab });
    expect(linkTo(wrapper, `ai-settings-pointer-${tab}`)).toMatchObject({
      name,
    });
  });

  it('has no pointer on Geral and on Pesquisa na web', () => {
    expect(has(mountPage(), 'ai-settings-pointer-general')).toBe(false);
    expect(has(mountPage({ tab: 'web' }), 'ai-settings-pointer-web')).toBe(
      false
    );
  });

  it('is a page for account administrators only, kept on tab changes', () => {
    const page = crmAiRoutes.routes[0].children[0];

    expect(page.name).toBe('settings_ai');
    expect(page.meta.permissions).toEqual(['administrator']);
    expect(page.meta.reuseOnQueryChange).toBe(true);
    expect(page.meta.stableScrollbar).toBe(true);
  });
});
