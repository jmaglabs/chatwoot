import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAdsAPI from 'dashboard/api/crmAds';
import CrmAdDetail from '../CrmAdDetail.vue';

const route = vi.hoisted(() => ({ params: { adId: '9' } }));

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => reactive(route),
}));
vi.mock('dashboard/api/crmAds', () => ({ default: { find: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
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

const daily = Array.from({ length: 30 }, (_, index) => ({
  date: `2026-11-${String(index + 1).padStart(2, '0')}`,
  clicks: index === 29 ? 2 : 0,
}));

const ad = {
  id: 9,
  source_id: '120000000000001',
  source_type: 'ad',
  platform: 'facebook',
  headline: 'Oferta de teste',
  body: 'Texto de teste',
  source_url: 'https://example.com/ad/1',
  media_type: 'image',
  picture_url: 'https://example.com/ad.jpg',
  clicks_count: 2,
  first_seen_at: '2026-11-30T10:00:00Z',
  last_seen_at: '2026-11-30T12:00:00Z',
  metrics: {
    clicks: 2,
    contacts: 2,
    answered: 1,
    leads: 1,
    deals: 1,
    won: 1,
  },
  daily,
  clicks: [
    {
      id: 1,
      clicked_at: '2026-11-30T12:00:00Z',
      contact_id: 5,
      contact_name: 'Cliente Teste',
      conversation_id: 77,
      lead: true,
    },
    {
      id: 2,
      clicked_at: '2026-11-30T10:00:00Z',
      contact_id: null,
      contact_name: null,
      conversation_id: null,
      lead: false,
    },
  ],
};

const mountPage = () =>
  mount(CrmAdDetail, { global: { stubs: { RouterLink: RouterLinkStub } } });

describe('Ad page', () => {
  beforeEach(() => CrmAdsAPI.find.mockReset());

  it('shows the ad, its funnel, the days and the latest people', async () => {
    CrmAdsAPI.find.mockResolvedValueOnce({ data: ad });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmAdsAPI.find).toHaveBeenCalledWith(
      '9',
      expect.objectContaining({ days: 30, time_zone: expect.any(String) }),
      expect.any(AbortSignal)
    );
    expect(wrapper.find('h1').text()).toBe('Oferta de teste');
    expect(wrapper.text()).toContain('Facebook · Ad');
    expect(wrapper.text()).toContain('50% of the people became a sale');
    expect(wrapper.find('a[target="_blank"]').attributes()).toMatchObject({
      href: 'https://example.com/ad/1',
      rel: 'noopener noreferrer',
    });
    expect(wrapper.find('[data-testid="ad-step-WON"]').text()).toContain('1');
    expect(wrapper.findAll('[data-testid="ad-daily"] > span')).toHaveLength(30);

    const links = wrapper
      .findAllComponents(RouterLinkStub)
      .map(link => link.props('to'));
    expect(links).toContainEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 77 },
      query: undefined,
    });
    expect(links).toContainEqual({
      name: 'crm_ads',
      params: undefined,
      query: undefined,
    });
    expect(wrapper.text()).toContain('Cliente Teste');
    expect(wrapper.text()).toContain('Removed contact');
    expect(wrapper.text()).toContain('Lead');
    wrapper.unmount();
  });

  it('asks again for all time without a period', async () => {
    CrmAdsAPI.find.mockResolvedValue({ data: ad });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'All')
      .trigger('click');
    await flushPromises();

    const [, params] = CrmAdsAPI.find.mock.calls.at(-1);
    expect(params).not.toHaveProperty('days');
    wrapper.unmount();
  });

  it('shows an error when the ad cannot be loaded', async () => {
    CrmAdsAPI.find.mockRejectedValueOnce(new Error('missing'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Could not load the ads.'
    );
    wrapper.unmount();
  });
});
