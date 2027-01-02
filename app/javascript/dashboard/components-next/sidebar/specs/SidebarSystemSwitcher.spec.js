import { mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/accountSystems.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/accountSystems.json';
import SidebarSystemSwitcher from '../SidebarSystemSwitcher.vue';

const page = { template: '<div />' };

const open = async ({
  systems = ['chat', 'social'],
  path = '/app/accounts/1/dashboard',
  isRow = false,
  locale = 'pt_BR',
} = {}) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId/systems',
        name: 'system_chooser',
        component: page,
      },
      {
        path: '/app/accounts/:accountId/dashboard',
        name: 'home',
        component: page,
      },
      {
        path: '/app/accounts/:accountId/social/posts',
        name: 'social_posts',
        meta: { system: 'social' },
        component: page,
      },
      {
        path: '/app/accounts/:accountId/profile/settings',
        name: 'profile_settings_index',
        component: page,
      },
    ],
  });
  await router.push(path);
  await router.isReady();

  const store = createStore({
    getters: {
      getCurrentUser: () => ({ id: 7, accounts: [{ id: 1, systems }] }),
      getCurrentAccountId: () => 1,
    },
  });

  return mount(SidebarSystemSwitcher, {
    props: { isRow },
    global: {
      plugins: [
        router,
        store,
        createI18n({
          legacy: false,
          locale,
          messages: { en, pt_BR: ptBR },
        }),
      ],
    },
  });
};

describe('SidebarSystemSwitcher', () => {
  beforeEach(() => window.sessionStorage.clear());

  it('opens the choice of the system from the rail', async () => {
    const wrapper = await open();
    const link = wrapper.get('[data-system-switcher]');

    expect(link.attributes('href')).toBe('/app/accounts/1/systems');
    expect(link.text()).toBe('Sistemas');
    expect(link.attributes('title')).toBe(
      'Trocar de sistema · Você está em Chat'
    );
  });

  it('says in which system the person is', async () => {
    const wrapper = await open({ path: '/app/accounts/1/social/posts' });

    expect(wrapper.get('[data-system-switcher]').attributes('title')).toBe(
      'Trocar de sistema · Você está em Redes sociais'
    );
  });

  it('keeps the system of the tab on the profile', async () => {
    window.sessionStorage.setItem('cw_system:1:7', 'social');
    const wrapper = await open({ path: '/app/accounts/1/profile/settings' });

    expect(wrapper.get('[data-system-switcher]').attributes('title')).toContain(
      'Redes sociais'
    );
  });

  it('is a full row on the menu of a phone', async () => {
    const wrapper = await open({ isRow: true });
    const link = wrapper.get('[data-system-switcher]');

    expect(link.attributes('href')).toBe('/app/accounts/1/systems');
    expect(link.text()).toContain('Trocar de sistema');
    expect(link.text()).toContain('Você está em Chat');
  });

  it('says the same in English', async () => {
    const wrapper = await open({ isRow: true, locale: 'en' });

    expect(wrapper.get('[data-system-switcher]').text()).toContain(
      'Switch system'
    );
    expect(wrapper.get('[data-system-switcher]').text()).toContain(
      'You are in Chat'
    );
  });

  it.each([false, true])(
    'does not show for who has a single system (row: %s)',
    async isRow => {
      const wrapper = await open({ systems: ['social'], isRow });

      expect(wrapper.find('[data-system-switcher]').exists()).toBe(false);
    }
  );
});
