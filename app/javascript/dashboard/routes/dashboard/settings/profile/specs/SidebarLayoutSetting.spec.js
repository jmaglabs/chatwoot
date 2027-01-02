import { mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import SidebarLayoutSetting from '../SidebarLayoutSetting.vue';

const page = { template: '<div />' };

const open = async ({ systems = ['chat', 'social'], last } = {}) => {
  if (last) window.sessionStorage.setItem('cw_system:1:7', last);

  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId/profile/settings',
        name: 'profile_settings_index',
        component: page,
      },
    ],
  });
  await router.push('/app/accounts/1/profile/settings');
  await router.isReady();

  const store = createStore({
    getters: {
      getCurrentUser: () => ({ id: 7, accounts: [{ id: 1, systems }] }),
      getCurrentAccountId: () => 1,
    },
  });

  return mount(SidebarLayoutSetting, {
    global: {
      plugins: [router, store],
      // The click falls on the button itself, as on the real one.
      stubs: { Button: { template: '<button data-organize />' } },
    },
  });
};

const setting = wrapper => wrapper.find('[data-sidebar-layout-setting]');

describe('SidebarLayoutSetting', () => {
  beforeEach(() => window.sessionStorage.clear());

  it('opens the organizer of the menu of the Chat', async () => {
    const organize = vi.fn();
    emitter.on(BUS_EVENTS.ORGANIZE_SIDEBAR, organize);

    const wrapper = await open({ last: 'chat' });
    await wrapper.get('[data-organize]').trigger('click');

    expect(organize).toHaveBeenCalledTimes(1);
    emitter.off(BUS_EVENTS.ORGANIZE_SIDEBAR, organize);
  });

  it('shows for someone who has not opened a system in the tab yet', async () => {
    expect(setting(await open()).exists()).toBe(true);
    expect(setting(await open({ systems: ['chat'] })).exists()).toBe(true);
  });

  it('has nothing to arrange with the menu of the social media on the screen', async () => {
    expect(setting(await open({ last: 'social' })).exists()).toBe(false);
  });

  it('has nothing to arrange for someone without the Chat', async () => {
    expect(setting(await open({ systems: ['social'] })).exists()).toBe(false);
  });
});
