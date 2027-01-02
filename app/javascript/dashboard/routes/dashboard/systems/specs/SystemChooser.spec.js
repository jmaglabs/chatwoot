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
      {
        path: '/app/accounts/:accountId/short-links',
        name: 'short_links',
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

  it('offers the short links where the installation has them', async () => {
    const { wrapper, router } = await open({
      systems: ['chat', 'social', 'links'],
    });

    expect(cardNames(wrapper)).toEqual(['chat', 'social', 'links']);
    const card = wrapper.get('[data-system="links"]');
    expect(card.text()).toContain('Links curtos');
    expect(card.text()).toContain('QR code');
    expect(card.attributes('href')).toBe('/app/accounts/1/short-links');

    await card.trigger('click');
    await flushPromises();

    expect(router.currentRoute.value.name).toBe('short_links');
  });

  it('names the short links in English too', async () => {
    const { wrapper } = await open({ systems: ['links'], locale: 'en' });

    expect(wrapper.get('[data-system="links"]').text()).toContain(
      'Short links'
    );
  });

  describe('for someone with no system', () => {
    it('says that nothing is open, and whom to ask', async () => {
      const { wrapper } = await open({ systems: [] });

      expect(wrapper.get('h1').text()).toBe('Nenhum sistema liberado');
      expect(wrapper.get('[data-system-empty]').text()).toContain(
        'Peça a um administrador'
      );
      expect(cardNames(wrapper)).toEqual([]);
      expect(wrapper.find('ul').exists()).toBe(false);
      expect(wrapper.find('[data-system-other-accounts]').exists()).toBe(false);
      expect(wrapper.get('[data-system-logout]').text()).toBe('Sair');
    });

    it('says the same in English', async () => {
      const { wrapper } = await open({ systems: [], locale: 'en' });

      expect(wrapper.get('h1').text()).toBe('No system is open to you');
      expect(wrapper.get('[data-system-empty]').text()).toContain(
        'Ask an administrator'
      );
    });

    it('shows the way to their other accounts', async () => {
      const { wrapper } = await open({
        systems: [],
        others: [
          { id: 2, name: 'Outra Loja', systems: ['chat'] },
          { id: 3, name: 'Terceira Loja', systems: [] },
        ],
      });

      const section = wrapper.get('[data-system-other-accounts]');
      expect(section.get('h2').text()).toBe('Suas outras contas');
      const ways = section.findAll('a');
      expect(ways.map(way => way.text())).toEqual([
        'Outra Loja',
        'Terceira Loja',
      ]);
      expect(ways.map(way => way.attributes('href'))).toEqual([
        '/app/accounts/2/systems',
        '/app/accounts/3/systems',
      ]);
    });
  });

  it('keeps the other accounts out of the way of who has a system', async () => {
    const { wrapper } = await open({
      others: [{ id: 2, name: 'Outra Loja', systems: ['chat'] }],
    });

    expect(wrapper.find('[data-system-other-accounts]').exists()).toBe(false);
    expect(wrapper.find('[data-system-empty]').exists()).toBe(false);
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
