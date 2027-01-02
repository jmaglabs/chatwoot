import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import Auth from 'dashboard/api/auth';
import en from 'dashboard/i18n/locale/en/accountSystems.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/accountSystems.json';
import SystemChooser from '../SystemChooser.vue';

vi.mock('dashboard/api/auth', () => ({ default: { logout: vi.fn() } }));

const page = { template: '<div />' };

const open = async ({
  systems = ['chat', 'social'],
  others = [],
  locale = 'pt_BR',
} = {}) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: page },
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
        path: '/app/accounts/:accountId/hub/:hub',
        name: 'nav_hub',
        component: page,
      },
    ],
  });
  await router.push('/app/accounts/1/systems');
  await router.isReady();

  const accounts = [{ id: 1, name: 'Loja Exemplo', systems }, ...others];
  const store = createStore({
    getters: {
      getCurrentUser: () => ({ id: 7, accounts }),
      getCurrentAccountId: () => 1,
      getCurrentAccount: () => accounts[0],
      getUserAccounts: () => accounts,
      'globalConfig/get': () => ({}),
    },
  });

  const wrapper = mount(SystemChooser, {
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
  return { wrapper, router };
};

const cardNames = wrapper =>
  wrapper.findAll('[data-system]').map(card => card.attributes('data-system'));

describe('SystemChooser', () => {
  beforeEach(() => Auth.logout.mockClear());

  it('asks which system to open, with one card per system', async () => {
    const { wrapper } = await open();

    expect(wrapper.get('h1').text()).toBe('Escolha o sistema');
    expect(cardNames(wrapper)).toEqual(['chat', 'social']);
    expect(wrapper.get('[data-system="chat"]').text()).toContain('Chat');
    expect(wrapper.get('[data-system="social"]').text()).toContain(
      'Redes sociais'
    );
    expect(wrapper.get('[data-system="social"]').text()).toContain(
      'Google Business'
    );
  });

  it('says the same in English', async () => {
    const { wrapper } = await open({ locale: 'en' });

    expect(wrapper.get('h1').text()).toBe('Choose a system');
    expect(wrapper.get('[data-system="social"]').text()).toContain(
      'Social media'
    );
  });

  it('takes each card to the home of its system', async () => {
    const { wrapper, router } = await open();

    expect(wrapper.get('[data-system="chat"]').attributes('href')).toBe(
      '/app/accounts/1/dashboard'
    );
    expect(wrapper.get('[data-system="social"]').attributes('href')).toBe(
      '/app/accounts/1/hub/social'
    );

    await wrapper.get('[data-system="social"]').trigger('click');
    await flushPromises();

    expect(router.currentRoute.value.name).toBe('nav_hub');
    expect(router.currentRoute.value.params.hub).toBe('social');
  });

  it('offers only what an administrator opened to the person', async () => {
    const { wrapper } = await open({ systems: ['social'] });

    expect(cardNames(wrapper)).toEqual(['social']);
  });

  it('names the account only for who is in more than one', async () => {
    const { wrapper: single } = await open();
    expect(single.find('[data-system-account]').exists()).toBe(false);

    const { wrapper: many } = await open({
      others: [{ id: 2, name: 'Outra Loja', systems: ['chat'] }],
    });
    expect(many.get('[data-system-account]').text()).toBe('Loja Exemplo');
  });

  it('lets the person leave instead of choosing', async () => {
    const { wrapper } = await open();

    const logout = wrapper.get('[data-system-logout]');
    expect(logout.text()).toBe('Sair');
    await logout.trigger('click');

    expect(Auth.logout).toHaveBeenCalledTimes(1);
  });
});
