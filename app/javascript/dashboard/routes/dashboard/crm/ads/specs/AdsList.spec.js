import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAdsAPI from 'dashboard/api/crmAds';
import AdsList from '../AdsList.vue';

vi.mock('dashboard/api/crmAds', () => ({ default: { list: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="tabs" /><slot name="actions" /></header>',
  },
}));

withFullI18n();

const metrics = {
  clicks: 4,
  contacts: 3,
  answered: 2,
  leads: 2,
  deals: 1,
  won: 1,
};
const ad = {
  id: 9,
  source_id: '120000000000001',
  source_type: 'ad',
  platform: 'instagram',
  headline: 'Oferta de teste',
  body: 'Texto de teste',
  source_url: 'https://example.com/ad/1',
  media_type: 'image',
  picture_url: null,
  clicks_count: 4,
  first_seen_at: '2026-12-01T10:00:00Z',
  last_seen_at: '2026-12-15T10:00:00Z',
  metrics,
};

const mountPage = () =>
  mount(AdsList, { global: { stubs: { RouterLink: RouterLinkStub } } });

describe('Ads list', () => {
  beforeEach(() => CrmAdsAPI.list.mockReset());

  it('lists each ad with its numbers and links to its page', async () => {
    CrmAdsAPI.list.mockResolvedValueOnce({
      data: {
        payload: [ad],
        totals: { ads: 1, ...metrics },
        next_page: null,
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmAdsAPI.list).toHaveBeenCalledWith(
      { days: 30, sort: 'recent', page: 1 },
      expect.any(AbortSignal)
    );
    const row = wrapper.find('[data-testid="ad-row"]');
    expect(row.text()).toContain('Oferta de teste');
    expect(row.text()).toContain('Instagram · Ad');
    expect(row.text()).toContain('ID 120000000000001');
    expect(row.text()).toContain('33%');
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ad',
      params: { adId: 9 },
      query: undefined,
    });
    expect(wrapper.find('[data-testid="ads-totals"]').text()).toContain(
      '33% of the people became a sale'
    );
    expect(wrapper.find('[data-testid="ad-picture-empty"]').exists()).toBe(
      true
    );
    wrapper.unmount();
  });

  it('reloads for another period and shows the empty state', async () => {
    CrmAdsAPI.list
      .mockResolvedValueOnce({
        data: { payload: [ad], totals: { ads: 1, ...metrics }, next_page: 2 },
      })
      .mockResolvedValueOnce({
        data: {
          payload: [],
          totals: { ads: 0, ...metrics, clicks: 0 },
          next_page: null,
        },
      });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.text()).toContain('Load more');

    await wrapper
      .findAll('button')
      .find(button => button.text() === '7 days')
      .trigger('click');
    await flushPromises();

    expect(CrmAdsAPI.list).toHaveBeenLastCalledWith(
      { days: 7, sort: 'recent', page: 1 },
      expect.any(AbortSignal)
    );
    expect(wrapper.find('[data-testid="ad-row"]').exists()).toBe(false);
    expect(wrapper.text()).toContain(
      'No ad brought a conversation in this period.'
    );
    wrapper.unmount();
  });

  it('offers a retry when the list fails', async () => {
    CrmAdsAPI.list.mockRejectedValueOnce(new Error('offline'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Could not load the ads.'
    );
    wrapper.unmount();
  });
});
