import { defineComponent, h, ref } from 'vue';
import { createStore } from 'vuex';
import { mount } from '@vue/test-utils';
import { usePolicy } from '../usePolicy';
import { useAccountModules } from '../useAccountModules';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: ref(1) }),
}));

const buildStore = features =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUser: () => ({
        accounts: [{ id: 1, role: 'administrator', permissions: [] }],
      }),
    },
    modules: {
      accounts: {
        namespaced: true,
        getters: {
          getAccount: () => id => ({ id, features }),
          isFeatureEnabledonAccount: () => (_id, flag) => !!features[flag],
        },
      },
      globalConfig: {
        namespaced: true,
        getters: {
          isOnChatwootCloud: () => false,
          isACustomBrandedInstance: () => false,
        },
      },
    },
  });

const run = (composable, store) => {
  let result;
  const Probe = defineComponent({
    setup() {
      result = composable();
      return () => h('div');
    },
  });
  mount(Probe, store ? { global: { plugins: [store] } } : {});
  return result;
};

describe('account modules in the sidebar, hubs and widgets', () => {
  it('hides the routes of an off module on a community install', () => {
    const { shouldShow } = run(
      usePolicy,
      buildStore({ crm_funnels: true, labels: false })
    );

    expect(shouldShow('crm_funnels', [], [])).toBe(true);
    expect(shouldShow('crm_ads', [], [])).toBe(false);
    expect(shouldShow('new_reports', [], [])).toBe(false);
    // Account resources (channels, inbox hub) follow the same rule.
    expect(shouldShow('inbox_hub', [], [])).toBe(false);
    expect(shouldShow('help_center', [], [])).toBe(false);
    // Flags that are not modules keep the community behaviour.
    expect(shouldShow('labels', [], [])).toBe(true);
    expect(shouldShow('', [], [])).toBe(true);
  });

  it('tells widgets whether a module is on', () => {
    const { isModuleOn } = run(
      useAccountModules,
      buildStore({ whatsapp_flows: true })
    );

    expect(isModuleOn('whatsapp_flows')).toBe(true);
    expect(isModuleOn('whatsapp_calls')).toBe(false);
    expect(isModuleOn('channel_telegram')).toBe(false);
    expect(isModuleOn('labels')).toBe(true);
  });

  it('keeps every module on for a widget mounted without a store', () => {
    const { isModuleOn } = run(useAccountModules);

    expect(isModuleOn('whatsapp_calls')).toBe(true);
  });
});
