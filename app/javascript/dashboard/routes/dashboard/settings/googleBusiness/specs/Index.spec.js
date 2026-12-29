import { defineComponent, h, KeepAlive, reactive, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import GoogleBusinessPage from '../Index.vue';

const route = reactive({ query: {} });
const replace = vi.fn();
const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ replace }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/googleBusiness', () => ({
  default: {
    getSettings: vi.fn(),
    authorize: vi.fn(),
    disconnect: vi.fn(),
    getProfiles: vi.fn(),
    saveProfiles: vi.fn(),
    saveAiSettings: vi.fn(),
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
    emits: ['confirm'],
    methods: { open() {}, close() {} },
    template: '<div />',
  },
}));

withFullI18n('pt_BR');

// Fictional data only: no real login and no call to Google.
const settings = (over = {}) => ({
  configured: true,
  connected: false,
  connected_at: null,
  connected_by: null,
  token_status: 'missing',
  token_error: null,
  profiles: [],
  ...over,
});
const store = {
  id: 3,
  location_name: 'locations/1',
  title: 'Loja',
  address: 'Rua 1',
  ai_mode: 'off',
  ai_instructions: null,
};
const connected = (over = {}) =>
  settings({
    connected: true,
    connected_at: '2026-12-18T12:00:00Z',
    connected_by: 'Pessoa Exemplo',
    token_status: 'ok',
    profiles: [store],
    ...over,
  });
const listed = (id, over = {}) => ({
  google_account_name: 'accounts/9',
  location_name: `locations/${id}`,
  title: `Loja ${id}`,
  address: 'Rua 1',
  verified: true,
  chosen: false,
  taken: false,
  ...over,
});
const refusal = message => ({ response: { data: { message } } });

const mountPage = async data => {
  if (data) GoogleBusinessAPI.getSettings.mockResolvedValueOnce({ data });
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
const options = wrapper =>
  wrapper.findAll('[data-testid="google-business-option"]');

describe('Google Business page', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    route.query = {};
  });

  it('starts the login on the page of Google', async () => {
    const assign = vi.fn();
    vi.stubGlobal('location', { assign });
    GoogleBusinessAPI.authorize.mockResolvedValue({
      data: { url: 'https://accounts.google.com/x' },
    });
    const wrapper = await mountPage(settings());

    expect(find(wrapper, 'profiles').exists()).toBe(false);
    await press(wrapper, 'connect');

    expect(assign).toHaveBeenCalledWith('https://accounts.google.com/x');
    vi.unstubAllGlobals();
  });

  it('does not offer the login while the Google app is missing', async () => {
    const wrapper = await mountPage(settings({ configured: false }));

    expect(find(wrapper, 'not-configured').text()).toContain('Super Admin');
    expect(find(wrapper, 'connect').attributes('disabled')).toBeDefined();
  });

  it('goes back to Conexões, not to the page of Google', async () => {
    const wrapper = await mountPage(settings());

    expect(
      wrapper.findComponent({ name: 'BaseSettingsHeader' }).props('backUrl')
    ).toEqual({ name: 'settings_inbox_list' });
  });

  it.each([
    ['connected', 'Google conectado'],
    ['denied', 'Nada mudou'],
    ['permission_missing', 'Faltou marcar a caixa'],
    ['incomplete', 'acesso que dure'],
    ['failed', 'não concluiu o login'],
    ['not_allowed', 'Só um administrador'],
  ])('tells once how the login ended: %s', async (result, text) => {
    route.query = { result };
    const wrapper = await mountPage(connected());

    expect(find(wrapper, 'result').text()).toContain(text);
    expect(replace).toHaveBeenCalledWith({ query: {} });
  });

  it('ignores a result it does not know', async () => {
    route.query = { result: 'toString' };

    expect(find(await mountPage(connected()), 'result').exists()).toBe(false);
  });

  it('forgets the result and reads the connection again on the next visit', async () => {
    route.query = { result: 'connected' };
    GoogleBusinessAPI.getSettings.mockResolvedValueOnce({ data: connected() });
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
    GoogleBusinessAPI.getSettings.mockResolvedValueOnce({ data: settings() });
    shown.value = true;
    await flushPromises();

    expect(find(wrapper, 'result').exists()).toBe(false);
    expect(find(wrapper, 'status').exists()).toBe(false);
  });

  it('offers to load again after a failure', async () => {
    GoogleBusinessAPI.getSettings.mockRejectedValueOnce(new Error());
    const wrapper = await mountPage();
    GoogleBusinessAPI.getSettings.mockResolvedValueOnce({ data: connected() });
    await press(wrapper, 'retry');

    expect(find(wrapper, 'status').text()).toContain('Pessoa Exemplo');
  });

  it('shows why Google refused the access and only offers to connect again', async () => {
    const wrapper = await mountPage(
      connected({ token_status: 'invalid', token_error: 'Acesso retirado.' })
    );

    expect(find(wrapper, 'status').text()).toBe('Acesso retirado.');
    expect(find(wrapper, 'connect').attributes('label')).toBe(
      'Conectar de novo'
    );
    expect(find(wrapper, 'profile').text()).toContain('Loja');
    expect(find(wrapper, 'choose').exists()).toBe(false);
  });

  it('disconnects after the confirmation', async () => {
    GoogleBusinessAPI.disconnect.mockResolvedValue({ data: settings() });
    const wrapper = await mountPage(connected());
    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Google Business desconectado.');
    expect(find(wrapper, 'connect').attributes('label')).toBe(
      'Conectar com o Google'
    );
  });

  describe('profiles', () => {
    it('opens the list by itself right after connecting', async () => {
      GoogleBusinessAPI.getProfiles.mockResolvedValue({
        data: { profiles: [listed(1), listed(2, { verified: false })] },
      });
      const wrapper = await mountPage(connected({ profiles: [] }));

      expect(options(wrapper)).toHaveLength(2);
      expect(options(wrapper)[1].text()).toContain('ainda não verificou');
    });

    it('asks Google nothing when profiles are already chosen', async () => {
      await mountPage(connected());

      expect(GoogleBusinessAPI.getProfiles).not.toHaveBeenCalled();
    });

    it('saves more than one profile', async () => {
      GoogleBusinessAPI.getProfiles.mockResolvedValue({
        data: { profiles: [listed(1, { chosen: true }), listed(2)] },
      });
      GoogleBusinessAPI.saveProfiles.mockResolvedValue({
        data: connected({
          profiles: [store, { ...store, location_name: 'locations/2' }],
        }),
      });
      const wrapper = await mountPage(connected());
      await press(wrapper, 'choose');
      await options(wrapper)[1].find('input').setValue(true);
      await find(wrapper, 'form').trigger('submit');
      await flushPromises();

      expect(GoogleBusinessAPI.saveProfiles).toHaveBeenCalledWith([
        'locations/1',
        'locations/2',
      ]);
      expect(
        wrapper.findAll('[data-testid="google-business-profile"]')
      ).toHaveLength(2);
    });

    it('locks a profile of another account', async () => {
      GoogleBusinessAPI.getProfiles.mockResolvedValue({
        data: { profiles: [listed(2, { taken: true })] },
      });
      const wrapper = await mountPage(connected({ profiles: [] }));

      expect(options(wrapper)[0].text()).toContain('em uso em outra conta');
      expect(
        options(wrapper)[0].find('input').attributes('disabled')
      ).toBeDefined();
    });

    it('drops on save a chosen profile that the login no longer sees', async () => {
      GoogleBusinessAPI.getProfiles.mockResolvedValue({
        data: { profiles: [listed(2, { chosen: true })] },
      });
      GoogleBusinessAPI.saveProfiles.mockResolvedValue({ data: connected() });
      const wrapper = await mountPage(connected());
      await press(wrapper, 'choose');

      expect(options(wrapper)[1].text()).toContain('não vê mais este perfil');
      await find(wrapper, 'form').trigger('submit');
      expect(GoogleBusinessAPI.saveProfiles).toHaveBeenCalledWith([
        'locations/2',
      ]);
    });

    it('explains a Google account without any profile and searches again', async () => {
      GoogleBusinessAPI.getProfiles.mockResolvedValueOnce({
        data: { profiles: [] },
      });
      const wrapper = await mountPage(connected({ profiles: [] }));
      expect(find(wrapper, 'none-found').text()).toContain(
        'não tem nenhum perfil de empresa'
      );

      GoogleBusinessAPI.getProfiles.mockResolvedValueOnce({
        data: { profiles: [listed(1)] },
      });
      await press(wrapper, 'search-again');
      expect(options(wrapper)).toHaveLength(1);
    });

    it('does not say that there is no profile when the search fails', async () => {
      GoogleBusinessAPI.getProfiles.mockResolvedValueOnce({
        data: { profiles: [] },
      });
      const wrapper = await mountPage(connected({ profiles: [] }));
      GoogleBusinessAPI.getProfiles.mockRejectedValueOnce(
        refusal('O Google não respondeu.')
      );
      GoogleBusinessAPI.getSettings.mockResolvedValueOnce({
        data: connected({ profiles: [] }),
      });
      await press(wrapper, 'search-again');

      expect(find(wrapper, 'profiles-error').text()).toBe(
        'O Google não respondeu.'
      );
      expect(find(wrapper, 'none-found').exists()).toBe(false);
      expect(find(wrapper, 'search-again').exists()).toBe(true);
    });

    it('asks to check the profiles after connecting again', async () => {
      const wrapper = await mountPage(connected({ profiles_to_check: true }));

      expect(find(wrapper, 'to-check').text()).toContain('conectada de novo');
      expect(find(wrapper, 'choose').exists()).toBe(true);
    });

    it('shows which profile has a problem, and what it is', async () => {
      const wrapper = await mountPage(
        connected({
          profiles: [
            { ...store, lost: true, reviews_error: 'Erro antigo.' },
            { ...store, location_name: 'locations/2', reviews_error: 'Falta.' },
            { ...store, location_name: 'locations/3' },
          ],
        })
      );
      const problems = wrapper
        .findAll('[data-testid="google-business-profile-problem"]')
        .map(problem => problem.text());

      expect(problems).toHaveLength(2);
      expect(problems[0]).toContain('não vê mais este perfil');
      expect(problems[1]).toBe('Falta.');
    });

    it('shows the reason that came from the server', async () => {
      GoogleBusinessAPI.getProfiles.mockRejectedValue(
        refusal('O Google ainda não liberou este projeto.')
      );
      GoogleBusinessAPI.getSettings.mockResolvedValue({
        data: connected({ profiles: [] }),
      });
      const wrapper = await mountPage();

      expect(find(wrapper, 'profiles-error').text()).toBe(
        'O Google ainda não liberou este projeto.'
      );
    });

    it('turns to "connect again" when the access falls during the search', async () => {
      GoogleBusinessAPI.getProfiles.mockRejectedValue(refusal('Recusado.'));
      const wrapper = await mountPage(connected());
      GoogleBusinessAPI.getSettings.mockResolvedValueOnce({
        data: connected({ token_status: 'invalid' }),
      });
      await press(wrapper, 'choose');

      expect(find(wrapper, 'status').text()).toContain('Conecte de novo');
      expect(find(wrapper, 'choose').exists()).toBe(false);
    });
  });

  describe('the answers of the AI', () => {
    const form = wrapper => find(wrapper, 'ai-form');
    const pick = async (wrapper, mode) => {
      await find(wrapper, `ai-${mode}`).find('input').trigger('change');
    };
    const submit = async wrapper => {
      await form(wrapper).trigger('submit');
      await flushPromises();
    };
    const saved = over =>
      GoogleBusinessAPI.saveAiSettings.mockResolvedValue({
        data: connected({ profiles: [{ ...store, ...over }] }),
      });

    it('are off, and nothing is sent without a change', async () => {
      const wrapper = await mountPage(connected());

      expect(find(wrapper, 'ai-off').find('input').element.checked).toBe(true);
      expect(find(wrapper, 'ai-warning').exists()).toBe(false);
      await submit(wrapper);
      expect(GoogleBusinessAPI.saveAiSettings).not.toHaveBeenCalled();
    });

    it('are saved with the instructions of the profile', async () => {
      saved({ ai_mode: 'suggest', ai_instructions: 'Seja breve.' });
      const wrapper = await mountPage(connected());
      await pick(wrapper, 'suggest');
      await form(wrapper).find('textarea').setValue('Seja breve.');
      await submit(wrapper);

      expect(GoogleBusinessAPI.saveAiSettings.mock.calls).toEqual([
        [3, { ai_mode: 'suggest', ai_instructions: 'Seja breve.' }],
      ]);
      expect(alert).toHaveBeenCalledWith('Configuração da IA salva.');
      expect(find(wrapper, 'ai-save').attributes('disabled')).toBeDefined();
    });

    it('go out alone only after the warning about n8n is confirmed', async () => {
      saved({ ai_mode: 'auto' });
      const wrapper = await mountPage(connected());
      await pick(wrapper, 'auto');
      expect(find(wrapper, 'ai-warning').text()).toContain('n8n');
      await submit(wrapper);
      expect(GoogleBusinessAPI.saveAiSettings).not.toHaveBeenCalled();

      form(wrapper).findComponent({ name: 'Dialog' }).vm.$emit('confirm');
      await flushPromises();
      expect(GoogleBusinessAPI.saveAiSettings).toHaveBeenCalledWith(3, {
        ai_mode: 'auto',
        ai_instructions: '',
      });
    });

    it('say why the AI cannot write, and keep the draft after an error', async () => {
      GoogleBusinessAPI.saveAiSettings.mockRejectedValue(
        refusal('Muito longo')
      );
      const wrapper = await mountPage(
        connected({ ai_problem: 'provider_missing' })
      );
      expect(find(wrapper, 'ai-problem').text()).toContain('Integrações');
      await form(wrapper).find('textarea').setValue('Texto');
      await submit(wrapper);

      expect(find(wrapper, 'ai-error').text()).toBe('Muito longo');
      expect(form(wrapper).find('textarea').element.value).toBe('Texto');
    });
  });
});
