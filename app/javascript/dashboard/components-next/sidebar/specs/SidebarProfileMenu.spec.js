import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import SidebarProfileMenu from '../SidebarProfileMenu.vue';

// The real one keeps its state in another copy of Vue here, so nothing would open.
vi.mock('@vueuse/core', async importOriginal => {
  const { ref } = await import('vue');
  return {
    ...(await importOriginal()),
    useToggle: () => {
      const state = ref(false);
      const toggle = (value = !state.value) => {
        state.value = value;
      };
      return [state, toggle];
    },
  };
});

const mountMenu = props =>
  mount(SidebarProfileMenu, {
    props,
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentUser: () => ({ available_name: 'Ana', email: 'a@b.c' }),
            getCurrentUserAvailability: () => 'online',
            getCurrentAccountId: () => 1,
            'globalConfig/get': () => ({}),
            'globalConfig/isACustomBrandedInstance': () => false,
            'accounts/isFeatureEnabledonAccount': () => () => false,
          },
        }),
      ],
      stubs: {
        Avatar: true,
        SidebarProfileMenuStatus: true,
        RouterLink: { template: '<a><slot /></a>' },
      },
    },
  });

describe('SidebarProfileMenu', () => {
  it.each([false, true])(
    'opens the organizer of the menu and closes itself (collapsed: %s)',
    async isCollapsed => {
      const wrapper = mountMenu({ isCollapsed });
      await wrapper.get('button').trigger('click');
      const item = wrapper
        .findAll('li button')
        .find(button => button.text() === 'NAV_HUB.ORGANIZE.OPEN');
      await item.trigger('click');
      expect(wrapper.emitted('organizeMenu')).toHaveLength(1);
      expect(wrapper.findAll('li')).toHaveLength(0);
    }
  );

  // A system without areas (Social media) has nothing to organize.
  it('leaves the organizer out where the menu has no areas', async () => {
    const wrapper = mountMenu({ canOrganize: false });
    await wrapper.get('button').trigger('click');
    const items = wrapper.findAll('li button').map(button => button.text());

    expect(items.length).toBeGreaterThan(0);
    expect(items).not.toContain('NAV_HUB.ORGANIZE.OPEN');
  });
});
