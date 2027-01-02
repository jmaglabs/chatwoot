import { defineComponent, h, ref } from 'vue';
import { createStore } from 'vuex';
import { mount } from '@vue/test-utils';
import { usePolicy } from '../usePolicy';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: ref(1) }),
}));

const buildStore = account =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUser: () => ({
        accounts: [
          { id: 1, role: 'agent', permissions: ['agent'], ...account },
          { id: 2, role: 'agent', permissions: ['agent'], systems: ['chat'] },
        ],
      }),
    },
    modules: {
      accounts: {
        namespaced: true,
        getters: {
          getAccount: () => id => ({ id, features: {} }),
          isFeatureEnabledonAccount: () => () => true,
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

const policyOf = account => {
  let result;
  const Probe = defineComponent({
    setup() {
      result = usePolicy();
      return () => h('div');
    },
  });
  mount(Probe, { global: { plugins: [buildStore(account)] } });
  return result;
};

describe('usePolicy', () => {
  describe('screens of a system', () => {
    it('shows the screens of the systems the person has', () => {
      const { shouldShow } = policyOf({ systems: ['chat', 'social'] });

      expect(shouldShow('', ['agent'], null, 'chat')).toBe(true);
      expect(shouldShow('', ['agent'], null, 'social')).toBe(true);
    });

    it('hides the screens of a system the person does not have', () => {
      const { shouldShow } = policyOf({ systems: ['social'] });

      expect(shouldShow('', ['agent'], null, 'chat')).toBe(false);
      expect(shouldShow('', ['agent'], null, 'social')).toBe(true);
      expect(shouldShow('', [], [], 'chat')).toBe(false);
    });

    it('reads the systems of the account that is open, not of another', () => {
      const { shouldShow } = policyOf({ systems: ['social'] });

      // Account 2 of the same person has only Chat.
      expect(shouldShow('', ['agent'], null, 'social')).toBe(true);
    });

    it('takes a system given as a ref', () => {
      const { shouldShow } = policyOf({ systems: ['chat'] });
      const system = ref('social');

      expect(shouldShow('', ['agent'], null, system)).toBe(false);
      system.value = 'chat';
      expect(shouldShow('', ['agent'], null, system)).toBe(true);
    });

    it('does not ask for a system when the screen has none', () => {
      const { shouldShow } = policyOf({ systems: ['social'] });

      expect(shouldShow('', ['agent'])).toBe(true);
      expect(shouldShow('', ['agent'], null, null)).toBe(true);
      expect(shouldShow('', ['agent'], null, '')).toBe(true);
    });

    it('counts a session without the list as having every system', () => {
      const { shouldShow } = policyOf({});

      expect(shouldShow('', ['agent'], null, 'chat')).toBe(true);
      expect(shouldShow('', ['agent'], null, 'social')).toBe(true);
    });

    it('still asks for the permission of the screen', () => {
      const { shouldShow } = policyOf({ systems: ['chat', 'social'] });

      expect(shouldShow('', ['administrator'], null, 'social')).toBe(false);
    });
  });
});
