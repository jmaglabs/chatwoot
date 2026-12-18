import { flushPromises, mount } from '@vue/test-utils';
import { createPinia } from 'pinia';
import { createRouter, createMemoryHistory } from 'vue-router';
import { createStore } from 'vuex';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CompanyAPI from 'dashboard/api/companies';
import { usePolicy } from 'dashboard/composables/usePolicy';
import CompaniesIndex from './CompaniesIndex.vue';

withFullI18n();
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/composables/useCompaniesPaywall', () => ({
  useCompaniesPaywall: () => ({ isReady: ref(true), showPaywall: ref(false) }),
}));

const company = (id, name, attributes = {}) => ({
  id,
  name,
  domain: `${name.toLowerCase()}.test`,
  contacts_count: 2,
  situation: 'active',
  ...attributes,
});

describe('CompaniesIndex', () => {
  let wrapper;
  let router;

  const visit = async (address, isAdmin = true) => {
    usePolicy.mockReturnValue({ checkPermissions: () => isAdmin });
    router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/companies',
          name: 'companies_dashboard_index',
          component: CompaniesIndex,
        },
        {
          path: '/companies/:companyId',
          name: 'companies_dashboard_show',
          component: { template: '<div />' },
        },
      ],
    });
    await router.push(address);
    wrapper = mount(CompaniesIndex, {
      global: {
        plugins: [
          router,
          createPinia(),
          createStore({ getters: { getUISettings: () => ({}) } }),
        ],
        stubs: {
          CompanyHeader: true,
          CompanyCreateDialog: true,
          BulkOperationDialog: {
            template: '<div />',
            methods: {
              start(options) {
                this.$emit('started', options);
              },
            },
          },
        },
      },
    });
    await flushPromises();
  };
  const button = text =>
    wrapper.findAll('button').find(item => item.text().includes(text));

  beforeEach(() => {
    vi.spyOn(CompanyAPI, 'get').mockResolvedValue({
      data: {
        payload: [company(1, 'Acme'), company(2, 'Beta')],
        meta: { total_count: 40, page: 1 },
      },
    });
  });
  afterEach(() => {
    wrapper.unmount();
    vi.restoreAllMocks();
  });

  it('asks the server for search and situation together', async () => {
    await visit('/companies?search=ac&situation=active&page=2');

    expect(CompanyAPI.get.mock.calls[0][0]).toMatchObject({
      q: 'ac',
      situation: 'active',
      page: 2,
      per_page: 25,
      sort: 'name',
    });
    expect(wrapper.get('footer').text()).toContain('26 – 40 of 40');
    expect(wrapper.get('tbody tr').text()).toContain('Active');
    expect(button('Online now')).toBeUndefined();
  });

  it('deletes the marked companies or the whole filter', async () => {
    await visit('/companies?situation=active');
    const operation = wrapper.findComponent({ ref: 'operationRef' });
    await wrapper.get('thead input[type="checkbox"]').setValue(true);
    await button('Delete').trigger('click');
    await button('Select all 40 in this filter').trigger('click');
    await button('Delete').trigger('click');

    expect(operation.emitted('started')).toEqual([
      [{ action: 'delete', ids: [1, 2] }],
      [{ action: 'delete', filters: { situation: 'active' } }],
    ]);
  });

  it('offers no deletion and no marks to an agent', async () => {
    await visit('/companies', false);

    expect(wrapper.text()).toContain('Acme');
    expect(wrapper.find('input[type="checkbox"]').exists()).toBe(false);
    expect(button('Delete')).toBeUndefined();
  });
});
