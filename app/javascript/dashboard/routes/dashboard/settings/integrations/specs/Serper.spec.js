import { mount, flushPromises } from '@vue/test-utils';
import Serper from '../Serper.vue';
import CrmAiAPI from 'dashboard/api/crmAi';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      [key, ...Object.values(params || {})].filter(Boolean).join(' | '),
    locale: { value: 'pt_BR' },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    getSettings: vi.fn(),
    saveWebSearchKey: vi.fn(),
    testWebSearchConnection: vi.fn(),
    removeWebSearchKey: vi.fn(),
  },
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<div><slot name="header" /><slot name="body" /></div>',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<header>{{ title }}</header>' },
}));

// Fictional data only: no real key, no call to Serper.
const serper = (overrides = {}) => ({
  id: 'serper',
  reads_pages: false,
  key_present: true,
  key_hint: '0000',
  key_updated_at: '2026-12-20T12:00:00Z',
  enabled: true,
  searches_this_month: 4,
  monthly_limit: 20,
  ...overrides,
});
const answer = (providers, settings = {}) => ({
  data: {
    settings: { encryption_available: true, ...settings },
    web_search: { providers },
  },
});
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const mountPage = async () => {
  const wrapper = mount(Serper, {
    global: { stubs: { Icon: true, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

describe('Integrações > Serper.dev', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows only the Serper card, with usage and limit, and who uses it', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      answer([{ id: 'tavily', key_present: false }, serper()])
    );
    const wrapper = await mountPage();

    expect(wrapper.find('header').text()).toBe(
      'INTEGRATION_SETTINGS.SERPER.NAME'
    );
    const titles = wrapper.findAll('h4').map(h => h.text());
    expect(titles).toEqual(['Serper.dev']);
    // On its own page the note does not send the person to this same page.
    expect(
      wrapper.get('[data-testid="ai-web-search-serper-note"]').text()
    ).toBe('CRM_AI.WEB_SEARCH.KEY.SERPER_NOTE_HERE');
    expect(wrapper.text()).toContain('CRM_AI.WEB_SEARCH.KEY.USAGE_OF | 4 | 20');
    expect(wrapper.findAll('[data-testid="serper-uses"] li')).toHaveLength(3);
    expect(has(wrapper, 'serper-encryption')).toBe(false);
  });

  it('asks for the key when the account has none', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      answer([serper({ key_present: false, key_hint: null, enabled: false })])
    );
    const wrapper = await mountPage();

    expect(wrapper.findAll('h4').map(h => h.text())).toEqual(['Serper.dev']);
    expect(has(wrapper, 'ai-web-search-limit')).toBe(false);
  });

  it('warns when the server cannot encrypt keys', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      answer([serper()], { encryption_available: false })
    );
    const wrapper = await mountPage();
    expect(has(wrapper, 'serper-encryption')).toBe(true);
  });

  it('offers to try again when loading fails', async () => {
    CrmAiAPI.getSettings.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();
    expect(has(wrapper, 'serper-load-error')).toBe(true);

    CrmAiAPI.getSettings.mockResolvedValue(answer([serper()]));
    await wrapper.get('[data-testid="serper-retry"]').trigger('click');
    await flushPromises();
    expect(has(wrapper, 'serper-load-error')).toBe(false);
    expect(wrapper.findAll('h4').map(h => h.text())).toEqual(['Serper.dev']);
  });
});
