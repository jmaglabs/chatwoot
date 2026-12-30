import { flushPromises, mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAds from '../CrmAds.vue';

const account = vi.hoisted(() => ({ id: null }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: account.id }),
}));
vi.mock('../AdsList.vue', () => ({
  default: { name: 'AdsList', template: '<div><slot name="views" /></div>' },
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
    wrapper = mount(CrmAds);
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

    await choose('Gasto e retorno');
    expect(find('AdsReport').exists()).toBe(true);
  });

  it('without an ad account shows only the list, with no notice', async () => {
    find('AdsReport').vm.$emit('noAdAccounts');
    await nextTick();

    expect(find('AdsReport').exists()).toBe(false);
    expect(find('AdsList').exists()).toBe(true);
    expect(wrapper.text()).toBe('');

    account.id.value = 2;
    await nextTick();
    expect(find('AdsReport').exists()).toBe(true);
  });
});
