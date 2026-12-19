import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import IntegrationHooks from '../IntegrationHooks.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

describe('IntegrationHooks', () => {
  const mountPage = async ({ integrationId, loaded = true, records = [] }) => {
    const replace = vi.fn();
    const store = createStore({
      modules: {
        integrations: {
          namespaced: true,
          getters: {
            getUIFlags: () => ({ isFetching: false }),
            getIntegration: () => id =>
              records.find(record => record.id === id) || {},
          },
          actions: { get: () => loaded },
        },
      },
    });
    shallowMount(IntegrationHooks, {
      props: { integrationId },
      global: {
        plugins: [store],
        mocks: { $t: key => key, $router: { replace } },
        stubs: { WootModal: true, WootDeleteModal: true },
      },
    });
    await flushPromises();
    return replace;
  };

  const linear = { id: 'linear', hook_type: 'account', hooks: [] };

  it.each(['openai', 'dyte'])(
    'goes back to the list from the old address of %s',
    async integrationId => {
      const replace = await mountPage({ integrationId, records: [linear] });

      expect(replace).toHaveBeenCalledWith({ name: 'settings_applications' });
    }
  );

  it('stays on an integration that exists', async () => {
    const replace = await mountPage({
      integrationId: 'linear',
      records: [linear],
    });

    expect(replace).not.toHaveBeenCalled();
  });

  it('stays when the list could not be loaded', async () => {
    const replace = await mountPage({ integrationId: 'openai', loaded: false });

    expect(replace).not.toHaveBeenCalled();
  });
});
