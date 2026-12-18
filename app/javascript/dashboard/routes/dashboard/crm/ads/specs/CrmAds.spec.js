import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAds from '../CrmAds.vue';

const account = vi.hoisted(() => ({ id: null }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: account.id,
    accountScopedRoute: name => ({ name }),
  }),
}));
vi.mock('../AdsList.vue', () => ({
  default: {
    name: 'AdsList',
    template: '<div><slot name="views" /><slot name="notice" /></div>',
  },
}));
vi.mock('../AdsReport.vue', () => ({
  default: {
    name: 'AdsReport',
    emits: ['noAdAccounts'],
    template: '<div><slot name="views" /></div>',
  },
}));

withFullI18n('pt_BR');

describe('Ads page', () => {
  let wrapper;
  const find = name => wrapper.findComponent({ name });

  beforeEach(() => {
    account.id = ref(1);
    wrapper = mount(CrmAds, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
  });
  afterEach(() => wrapper.unmount());

  it('opens on the report and switches to the list and back', async () => {
    const choose = async label => {
      await wrapper
        .findAll('button')
        .find(button => button.text() === label)
        .trigger('click');
      await flushPromises();
    };
    expect(find('AdsReport').exists()).toBe(true);

    await choose('Conversas');
    expect(find('AdsReport').exists()).toBe(false);
    expect(find('AdsList').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ads-connect"]').exists()).toBe(false);

    await choose('Gasto e retorno');
    expect(find('AdsReport').exists()).toBe(true);
  });

  it('without an ad account shows only the list and how to connect', async () => {
    find('AdsReport').vm.$emit('noAdAccounts');
    await nextTick();

    expect(find('AdsList').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ads-views"]').exists()).toBe(false);
    const notice = wrapper.find('[data-testid="ads-connect"]');
    expect(notice.text()).toContain('escolha as contas de anúncios');
    expect(
      notice.findAllComponents(RouterLinkStub).map(link => link.props('to'))
    ).toEqual([
      { name: 'meta_capi_settings' },
      { name: 'google_ads_settings' },
    ]);

    account.id.value = 2;
    await nextTick();
    expect(find('AdsReport').exists()).toBe(true);
  });
});
