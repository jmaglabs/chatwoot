import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import CrmAds from '../CrmAds.vue';

vi.mock('dashboard/api/metaCapi', () => ({
  default: { getSettings: vi.fn(), checkToken: vi.fn() },
}));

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

const settings = (status, accounts = []) => ({
  data: {
    ads: {
      required_permission: 'ads_read',
      login: status && { inbox_id: 7, inbox_name: 'Loja', status },
      accounts,
    },
  },
});

describe('Ads page', () => {
  let wrapper;
  const find = name => wrapper.findComponent({ name });

  beforeEach(() => {
    vi.clearAllMocks();
    MetaCapiAPI.getSettings.mockResolvedValue(settings(null));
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

  const withoutAdAccounts = async () => {
    find('AdsReport').vm.$emit('noAdAccounts');
    await flushPromises();
  };

  it('says the Instagram login lacks the permission and offers to reconnect', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue(settings('missing'));
    await withoutAdAccounts();

    const notice = wrapper.find('[data-testid="ads-connect"]');
    expect(notice.text()).toContain('falta liberar os anúncios');
    expect(notice.text()).toContain('caixa Loja não tem permissão');
    expect(
      notice.find('[data-testid="meta-ads-login-reconnect"]').exists()
    ).toBe(true);
    expect(MetaCapiAPI.checkToken).not.toHaveBeenCalled();
  });

  it('opens the report when the login that reads the ads brings its ad accounts', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue(settings('ok'));
    MetaCapiAPI.checkToken.mockResolvedValue(
      settings('ok', [{ external_id: '1' }])
    );
    await withoutAdAccounts();

    expect(find('AdsReport').exists()).toBe(true);
    expect(MetaCapiAPI.checkToken).toHaveBeenCalledTimes(1);
  });

  it('asks to choose when the login brings no ad account or nothing loads', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue(settings('ok'));
    MetaCapiAPI.checkToken.mockRejectedValue(new Error('down'));
    await withoutAdAccounts();

    const notice = wrapper.find('[data-testid="ads-connect"]');
    expect(notice.text()).toContain('escolha as contas de anúncios');
    expect(find('AdsList').exists()).toBe(true);
  });

  it('ignores the answer of the account left behind', async () => {
    let answer;
    MetaCapiAPI.getSettings.mockReturnValue(
      new Promise(resolve => {
        answer = resolve;
      })
    );
    find('AdsReport').vm.$emit('noAdAccounts');
    await nextTick();
    account.id.value = 2;
    await nextTick();
    answer(settings('ok'));
    await flushPromises();

    expect(MetaCapiAPI.checkToken).not.toHaveBeenCalled();
  });
});
