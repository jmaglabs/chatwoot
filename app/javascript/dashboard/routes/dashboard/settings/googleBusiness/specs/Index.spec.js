import { defineComponent, h, KeepAlive, reactive, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import GoogleBusinessPage from '../Index.vue';
import { login, refusal, settings, store } from './fixtures';

const route = reactive({ query: {} });
const { alert, push, replace } = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  replace: vi.fn(),
}));

vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ push, replace }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, ...(params && { params }) }),
  }),
}));
vi.mock('dashboard/api/googleBusiness', () => ({
  default: {
    getSettings: vi.fn(),
    authorize: vi.fn(),
    removeLogin: vi.fn(),
    getAvailableProfiles: vi.fn(),
    addProfiles: vi.fn(),
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    name: 'BaseSettingsHeader',
    props: ['title', 'backUrl'],
    template: '<h1>{{ title }}</h1>',
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title'],
    emits: ['confirm'],
    methods: { open() {}, close() {} },
    template: '<div><slot /></div>',
  },
}));

withFullI18n('pt_BR');

const listed = (id, over = {}) => ({
  google_account_name: 'accounts/9',
  location_name: `locations/${id}`,
  title: `Loja ${id}`,
  address: 'Rua Exemplo, 1',
  verified: true,
  connected: false,
  known: false,
  taken: false,
  ...over,
});
const googleHas = (...profiles) =>
  GoogleBusinessAPI.getAvailableProfiles.mockResolvedValue({
    data: { profiles },
  });

const mountPage = async data => {
  if (data) GoogleBusinessAPI.getSettings.mockResolvedValue({ data });
  const wrapper = mount(GoogleBusinessPage);
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) =>
  wrapper.find(`[data-testid="google-business-${id}"]`);
const press = async (wrapper, id) => {
  await find(wrapper, id).trigger('click');
  await flushPromises();
};
const all = (wrapper, id) =>
  wrapper.findAll(`[data-testid="google-business-${id}"]`);
const submit = async wrapper => {
  await find(wrapper, 'form').trigger('submit');
  await flushPromises();
};

describe('Nova conexão: Google Business', () => {
  const assign = vi.fn();

  beforeEach(() => {
    vi.resetAllMocks();
    route.query = {};
    vi.stubGlobal('location', { assign });
    GoogleBusinessAPI.authorize.mockResolvedValue({
      data: { url: 'https://accounts.google.com/x' },
    });
  });
  afterEach(() => vi.unstubAllGlobals());

  it('starts the first login on the page of Google', async () => {
    const wrapper = await mountPage(settings());

    expect(find(wrapper, 'connect').attributes('label')).toBe(
      'Conectar com o Google'
    );
    await press(wrapper, 'connect');

    expect(GoogleBusinessAPI.authorize).toHaveBeenCalledWith({
      connectionId: undefined,
    });
    expect(assign).toHaveBeenCalledWith('https://accounts.google.com/x');
  });

  it('enters with one more Google account beside the ones that are there', async () => {
    const wrapper = await mountPage(
      settings([login(), login({ id: 8, google_account: 'Outra Pessoa' })])
    );

    expect(all(wrapper, 'login')).toHaveLength(2);
    expect(find(wrapper, 'login').text()).toContain('Pessoa Google');
    expect(find(wrapper, 'login').text()).toContain('Loja Um');
    expect(find(wrapper, 'connect').attributes('label')).toBe(
      'Usar outra conta do Google'
    );
    await press(wrapper, 'connect');
    expect(GoogleBusinessAPI.authorize).toHaveBeenCalledWith({
      connectionId: undefined,
    });
  });

  it('uses a login that is there without entering again', async () => {
    const wrapper = await mountPage(settings([login()]));
    expect(GoogleBusinessAPI.getAvailableProfiles).not.toHaveBeenCalled();
    await press(wrapper, 'choose');

    expect(push).toHaveBeenCalledWith({ query: { login: 7 } });
    expect(GoogleBusinessAPI.authorize).not.toHaveBeenCalled();
  });

  it('renews a login that Google refused, and only that one', async () => {
    const wrapper = await mountPage(
      settings([
        login({ token_status: 'invalid', token_error: 'Acesso retirado.' }),
      ])
    );

    expect(find(wrapper, 'status').text()).toBe('Acesso retirado.');
    expect(find(wrapper, 'choose').exists()).toBe(false);
    await press(wrapper, 'reconnect');
    expect(GoogleBusinessAPI.authorize).toHaveBeenCalledWith({
      connectionId: 7,
    });
  });

  it('removes only a login without profiles', async () => {
    GoogleBusinessAPI.removeLogin.mockResolvedValue({
      data: settings([login()]),
    });
    const wrapper = await mountPage(
      settings([login(), login({ id: 8, profiles: [] })])
    );
    expect(all(wrapper, 'remove')).toHaveLength(1);

    await press(wrapper, 'remove');
    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(GoogleBusinessAPI.removeLogin).toHaveBeenCalledWith(8);
    expect(all(wrapper, 'login')).toHaveLength(1);
  });

  it('does not offer the login while the Google app is missing', async () => {
    const wrapper = await mountPage(settings([], { configured: false }));

    expect(find(wrapper, 'not-configured').text()).toContain('Super Admin');
    expect(find(wrapper, 'connect').attributes('disabled')).toBeDefined();
  });

  it('shows why the login did not start', async () => {
    GoogleBusinessAPI.authorize.mockRejectedValue(refusal('Falta o app.'));
    const wrapper = await mountPage(settings());
    await press(wrapper, 'connect');

    expect(find(wrapper, 'error').text()).toBe('Falta o app.');
  });

  it('goes back to Conexões, not to the page of Google', async () => {
    const wrapper = await mountPage(settings());

    expect(
      wrapper.findComponent({ name: 'BaseSettingsHeader' }).props('backUrl')
    ).toEqual({ name: 'settings_inbox_list' });
  });

  it.each([
    ['connected', 'Google conectado'],
    ['other_account', 'outra conta do Google'],
    ['denied', 'Nada mudou'],
    ['permission_missing', 'Faltou marcar a caixa'],
    ['incomplete', 'acesso que dure'],
    ['failed', 'não concluiu o login'],
    ['not_allowed', 'Só um administrador'],
  ])('tells once how the login ended: %s', async (result, text) => {
    route.query = { result };
    const wrapper = await mountPage(settings([login()]));

    expect(find(wrapper, 'result').text()).toContain(text);
    expect(replace).toHaveBeenCalledWith({ query: {} });
  });

  it('ignores a result it does not know', async () => {
    route.query = { result: 'toString' };
    const wrapper = await mountPage(settings());

    expect(find(wrapper, 'result').exists()).toBe(false);
  });

  it('forgets the result and reads the connections again on the next visit', async () => {
    route.query = { result: 'connected' };
    GoogleBusinessAPI.getSettings.mockResolvedValue({
      data: settings([login()]),
    });
    const shown = ref(true);
    const wrapper = mount(
      defineComponent(
        () => () =>
          h(KeepAlive, () => (shown.value ? h(GoogleBusinessPage) : null))
      )
    );
    await flushPromises();
    expect(find(wrapper, 'result').exists()).toBe(true);

    shown.value = false;
    await flushPromises();
    GoogleBusinessAPI.getSettings.mockResolvedValue({ data: settings() });
    shown.value = true;
    await flushPromises();

    expect(find(wrapper, 'result').exists()).toBe(false);
    expect(find(wrapper, 'login').exists()).toBe(false);
  });

  it('offers to load again after a failure', async () => {
    GoogleBusinessAPI.getSettings.mockRejectedValueOnce(new Error());
    const wrapper = await mountPage();
    GoogleBusinessAPI.getSettings.mockResolvedValue({
      data: settings([login()]),
    });
    await press(wrapper, 'retry');

    expect(find(wrapper, 'login').text()).toContain('Pessoa Exemplo');
  });

  describe('choosing the profiles of a login', () => {
    beforeEach(() => {
      route.query = { login: '7' };
    });

    it('opens right after connecting, and a reload keeps it open', async () => {
      route.query = { login: '7', result: 'connected' };
      googleHas(listed(1), listed(2, { verified: false }));
      const wrapper = await mountPage(settings([login({ profiles: [] })]));

      expect(replace).toHaveBeenCalledWith({ query: { login: '7' } });
      expect(GoogleBusinessAPI.getAvailableProfiles).toHaveBeenCalledWith(7);
      expect(all(wrapper, 'option')).toHaveLength(2);
      expect(all(wrapper, 'option')[1].text()).toContain('ainda não verificou');
      expect(find(wrapper, 'save').attributes('disabled')).toBeDefined();
    });

    it('sends only the new ones, and more than one goes to Conexões', async () => {
      googleHas(listed(1, { connected: true }), listed(2), listed(3));
      GoogleBusinessAPI.addProfiles.mockResolvedValue({
        data: settings([
          login({
            profiles: [1, 2, 3].map(id =>
              store({ id, location_name: `locations/${id}` })
            ),
          }),
        ]),
      });
      const wrapper = await mountPage(settings([login()]));
      const inputs = all(wrapper, 'option').map(option => option.find('input'));

      expect(inputs[0].element.checked).toBe(true);
      expect(inputs[0].attributes('disabled')).toBeDefined();
      await inputs[1].setValue(true);
      await inputs[2].setValue(true);
      await submit(wrapper);

      expect(GoogleBusinessAPI.addProfiles).toHaveBeenCalledWith(7, [
        'locations/2',
        'locations/3',
      ]);
      expect(alert).toHaveBeenCalledWith('2 perfis conectados.');
      expect(push).toHaveBeenCalledWith({ name: 'settings_inbox_list' });
    });

    it('goes from a single new profile to its settings', async () => {
      googleHas(listed(2));
      GoogleBusinessAPI.addProfiles.mockResolvedValue({
        data: settings([
          login({
            profiles: [store(), store({ id: 4, location_name: 'locations/2' })],
          }),
        ]),
      });
      const wrapper = await mountPage(settings([login()]));
      await submit(wrapper);

      expect(alert).toHaveBeenCalledWith('Perfil conectado.');
      expect(push).toHaveBeenCalledWith({
        name: 'google_business_profile',
        params: { profileId: 4 },
      });
    });

    it('locks a profile of another account of the system', async () => {
      googleHas(listed(2, { taken: true }));
      const wrapper = await mountPage(settings([login()]));

      const option = find(wrapper, 'option');
      expect(option.text()).toContain('em uso em outra conta');
      expect(option.find('input').attributes('disabled')).toBeDefined();
      expect(find(wrapper, 'none-free').exists()).toBe(true);
      expect(find(wrapper, 'save').exists()).toBe(false);
    });

    it('offers a profile whose login stopped, with what it has', async () => {
      googleHas(listed(2, { known: true }), listed(3));
      const wrapper = await mountPage(settings([login()]));

      const option = find(wrapper, 'option');
      expect(option.text()).toContain('as avaliações continuam');
      expect(option.find('input').attributes('disabled')).toBeUndefined();
    });

    it('explains a Google account without any profile and searches again', async () => {
      googleHas();
      const wrapper = await mountPage(settings([login({ profiles: [] })]));
      expect(find(wrapper, 'none-found').text()).toContain(
        'não tem nenhum perfil de empresa'
      );

      googleHas(listed(1));
      await press(wrapper, 'search-again');
      expect(all(wrapper, 'option')).toHaveLength(1);
    });

    it('shows the reason that came from the server, not an empty list', async () => {
      GoogleBusinessAPI.getAvailableProfiles.mockRejectedValue(
        refusal('O Google ainda não liberou este projeto.')
      );
      const wrapper = await mountPage(settings([login({ profiles: [] })]));

      expect(find(wrapper, 'profiles-error').text()).toBe(
        'O Google ainda não liberou este projeto.'
      );
      expect(find(wrapper, 'none-found').exists()).toBe(false);
      expect(find(wrapper, 'search-again').exists()).toBe(true);
    });

    it('keeps the choice when it is not saved', async () => {
      googleHas(listed(2));
      GoogleBusinessAPI.addProfiles.mockRejectedValue(refusal('Em uso.'));
      const wrapper = await mountPage(settings([login()]));
      await submit(wrapper);

      expect(find(wrapper, 'profiles-error').text()).toBe('Em uso.');
      expect(find(wrapper, 'option').find('input').element.checked).toBe(true);
      expect(push).not.toHaveBeenCalled();
    });

    it('turns to "connect again" when the access falls during the search', async () => {
      GoogleBusinessAPI.getAvailableProfiles.mockRejectedValue(refusal('Não.'));
      GoogleBusinessAPI.getSettings
        .mockResolvedValueOnce({ data: settings([login()]) })
        .mockResolvedValue({
          data: settings([login({ token_status: 'invalid' })]),
        });
      const wrapper = await mountPage();

      expect(find(wrapper, 'status').text()).toContain('Conecte de novo');
      expect(find(wrapper, 'reconnect').exists()).toBe(true);
    });
  });
});
