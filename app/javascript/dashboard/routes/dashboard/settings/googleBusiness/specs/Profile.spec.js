import { reactive } from 'vue';
import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import ProfilePage from '../Profile.vue';
import { login, refusal, settings, store } from './fixtures';

const route = reactive({ path: '/perfil', params: {}, query: {} });
const { alert, push, replace } = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  replace: vi.fn(),
}));

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => ({ push, replace }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({
      name,
      ...(query && { query }),
    }),
  }),
}));
vi.mock('dashboard/api/googleBusiness', () => ({
  default: {
    getSettings: vi.fn(),
    authorize: vi.fn(),
    saveAiSettings: vi.fn(),
    removeProfile: vi.fn(),
  },
}));
vi.mock('dashboard/api/googleBusinessReviews', () => ({
  default: { getBacklog: vi.fn(), startBacklog: vi.fn() },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    name: 'BaseSettingsHeader',
    props: ['title', 'description', 'backUrl'],
    template:
      '<div><h1>{{ title }}</h1><p>{{ description }}</p><slot name="actions" /></div>',
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'description'],
    emits: ['confirm'],
    methods: { open() {}, close() {} },
    template: '<div><slot /></div>',
  },
}));

withFullI18n('pt_BR');

const other = store({ id: 4, title: 'Loja Dois', ai_mode: 'suggest' });
const two = over => settings([login({ profiles: [store(), other], ...over })]);

const mountPage = async (data = two()) => {
  if (data) GoogleBusinessAPI.getSettings.mockResolvedValue({ data });
  const wrapper = mount(ProfilePage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) =>
  wrapper.find(`[data-testid="google-business-${id}"]`);
const press = async (wrapper, id) => {
  await find(wrapper, id).trigger('click');
  await flushPromises();
};

describe('the page of a Google Business profile', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    route.params = { profileId: '3' };
    route.query = {};
  });

  it('is only of that profile', async () => {
    const wrapper = await mountPage();

    expect(wrapper.find('h1').text()).toBe('Loja Um');
    expect(wrapper.text()).toContain('Rua Exemplo, 1');
    expect(wrapper.text()).not.toContain('Loja Dois');
    expect(
      wrapper.findAll('[data-testid="google-business-ai-form"]')
    ).toHaveLength(1);
    expect(find(wrapper, 'ai-off').find('input').element.checked).toBe(true);
  });

  it('opens the reviews of the profile', async () => {
    const wrapper = await mountPage();

    expect(
      wrapper
        .findAllComponents(RouterLinkStub)
        .map(link => link.props('to'))
        .find(({ name }) => name)
    ).toEqual({ name: 'google_business_reviews', query: { profile: 3 } });
  });

  it('has one tab for each subject', async () => {
    const wrapper = await mountPage();

    expect(find(wrapper, 'tab-ai').attributes('aria-current')).toBe('page');
    expect(
      find(wrapper, 'tabs')
        .findAllComponents(RouterLinkStub)
        .map(link => link.props('to').query.tab)
    ).toEqual(['ai', 'old_reviews', 'connection']);
  });

  it('says that a removed profile is not here', async () => {
    route.params = { profileId: '99' };
    const wrapper = await mountPage();

    expect(find(wrapper, 'gone').text()).toContain('não está mais conectado');
    expect(find(wrapper, 'tabs').exists()).toBe(false);
  });

  it.each([
    [{ token_status: 'invalid' }, 'Conecte de novo'],
    [{ profiles_to_check: true }, 'Conferindo'],
    [{ profiles: [store({ lost: true })] }, 'não vê mais este perfil'],
    [{ profiles: [store({ reviews_error: 'Sem acesso.' })] }, 'Sem acesso.'],
  ])('says in every tab what stops it: %j', async (over, text) => {
    const wrapper = await mountPage(two(over));

    expect(find(wrapper, 'problem').text()).toContain(text);
  });

  it('offers to load again after a failure', async () => {
    GoogleBusinessAPI.getSettings.mockRejectedValueOnce(new Error());
    const wrapper = await mountPage(null);
    GoogleBusinessAPI.getSettings.mockResolvedValue({ data: two() });
    await press(wrapper, 'retry');

    expect(wrapper.find('h1').text()).toBe('Loja Um');
  });

  describe('connection', () => {
    beforeEach(() => {
      route.query = { tab: 'connection' };
    });

    it('shows the login and which other profiles use it', async () => {
      const wrapper = await mountPage();

      expect(find(wrapper, 'account').text()).toBe('Pessoa Google');
      expect(find(wrapper, 'login').text()).toContain('Pessoa Exemplo');
      expect(find(wrapper, 'status').text()).toBe('Login funcionando.');
      expect(find(wrapper, 'shared').text()).toContain('Loja Dois');
    });

    it('connects the same login again and comes back to this page', async () => {
      const assign = vi.fn();
      vi.stubGlobal('location', { assign });
      GoogleBusinessAPI.authorize.mockResolvedValue({
        data: { url: 'https://accounts.google.com/x' },
      });
      const wrapper = await mountPage();
      await press(wrapper, 'connect');

      expect(GoogleBusinessAPI.authorize).toHaveBeenCalledWith({
        connectionId: 7,
        profileId: 3,
      });
      expect(assign).toHaveBeenCalledWith('https://accounts.google.com/x');
      vi.unstubAllGlobals();
    });

    it.each([
      ['connected', 'conectado de novo'],
      ['other_account', 'nada mudou'],
      ['unconfirmed', 'não confirmou qual conta'],
      ['profiles_missing', 'não vê todos os perfis'],
    ])('tells how the new login ended: %s', async (result, text) => {
      route.query = { result, login: '7' };
      const wrapper = await mountPage();

      expect(find(wrapper, 'result').text()).toContain(text);
      expect(replace).toHaveBeenCalledWith({ query: { tab: 'connection' } });
    });

    it('removes only this profile, and says that the login stays', async () => {
      GoogleBusinessAPI.removeProfile.mockResolvedValue({ data: settings() });
      const wrapper = await mountPage();
      await press(wrapper, 'remove');

      const dialog = wrapper
        .findAllComponents({ name: 'Dialog' })
        .find(item => item.props('title') === 'Remover Loja Um?');
      expect(dialog.props('description')).toContain('Nada muda no Google');
      expect(find(wrapper, 'remove-login').text()).toContain('continua');

      dialog.vm.$emit('confirm');
      await flushPromises();
      expect(GoogleBusinessAPI.removeProfile).toHaveBeenCalledWith(3);
      expect(alert).toHaveBeenCalledWith('Perfil removido.');
      expect(push).toHaveBeenCalledWith({ name: 'settings_inbox_list' });
    });

    it('says that the login goes with the last profile, and shows a failure', async () => {
      GoogleBusinessAPI.removeProfile.mockRejectedValue(refusal('Não deu.'));
      const wrapper = await mountPage(settings([login()]));
      await press(wrapper, 'remove');
      expect(find(wrapper, 'remove-login').text()).toContain('último perfil');

      wrapper
        .findAllComponents({ name: 'Dialog' })
        .find(item => item.props('title') === 'Remover Loja Um?')
        .vm.$emit('confirm');
      await flushPromises();
      expect(find(wrapper, 'remove-error').text()).toBe('Não deu.');
      expect(push).not.toHaveBeenCalled();
    });
  });

  describe('old reviews', () => {
    const run = over => ({
      status: 'running',
      total: 10,
      processed: 4,
      created: 4,
      cost_cents: 1,
      profile_id: 3,
      ...over,
    });
    const backlog = over => ({
      data: {
        estimate: { count: 2, total_cents: 1, cap_cents: 2 },
        run: run(over),
      },
    });

    beforeEach(() => {
      route.query = { tab: 'old_reviews' };
    });

    it('counts only the ones of this profile', async () => {
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(backlog());
      const wrapper = await mountPage();

      expect(GoogleBusinessReviewsAPI.getBacklog).toHaveBeenCalledWith({
        profileId: '3',
      });
      expect(wrapper.text()).toContain('4 de 10');
      wrapper.unmount();
    });

    it.each([
      [{ profile_id: 4, profile_title: 'Loja Dois' }, 'de Loja Dois: 4 de 10'],
      [{ profile_id: 4, profile_title: null }, 'as respostas: 4 de 10'],
      [{ profile_id: null }, 'de todos os perfis: 4 de 10'],
    ])('says whose answers the AI is writing: %s', async (over, text) => {
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(backlog(over));
      const wrapper = await mountPage();

      expect(wrapper.find('[data-testid="google-old-text"]').text()).toContain(
        text
      );
      expect(wrapper.find('[data-testid="google-old-stop"]').exists()).toBe(
        true
      );
      wrapper.unmount();
    });

    it('does not show how the work for another profile ended', async () => {
      GoogleBusinessReviewsAPI.getBacklog.mockResolvedValue(
        backlog({ profile_id: 4, status: 'ok', finished_at: 1766001000 })
      );
      const wrapper = await mountPage();

      expect(wrapper.find('[data-testid="google-old-run"]').exists()).toBe(
        false
      );
      wrapper.unmount();
    });
  });

  describe('the answers of the AI', () => {
    const form = wrapper => find(wrapper, 'ai-form');
    const pick = (wrapper, mode) =>
      find(wrapper, `ai-${mode}`).find('input').trigger('change');
    const submit = async wrapper => {
      await form(wrapper).trigger('submit');
      await flushPromises();
    };
    const saved = over =>
      GoogleBusinessAPI.saveAiSettings.mockResolvedValue({
        data: two({ profiles: [store(over), other] }),
      });

    it('are off, and nothing is sent without a change', async () => {
      const wrapper = await mountPage();

      expect(find(wrapper, 'ai-warning').exists()).toBe(false);
      await submit(wrapper);
      expect(GoogleBusinessAPI.saveAiSettings).not.toHaveBeenCalled();
    });

    it('are saved with the instructions of the profile', async () => {
      saved({ ai_mode: 'suggest', ai_instructions: 'Seja breve.' });
      const wrapper = await mountPage();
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
      const wrapper = await mountPage();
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

    it('say why the AI cannot write, and keep the draft after an error and in another tab', async () => {
      GoogleBusinessAPI.saveAiSettings.mockRejectedValue(
        refusal('Muito longo')
      );
      const wrapper = await mountPage(
        settings([login()], { ai_problem: 'provider_missing' })
      );
      expect(find(wrapper, 'ai-problem').text()).toContain('Integrações');
      await form(wrapper).find('textarea').setValue('Texto');
      await submit(wrapper);
      expect(find(wrapper, 'ai-error').text()).toBe('Muito longo');

      route.query = { tab: 'connection' };
      await flushPromises();
      route.query = { tab: 'ai' };
      await flushPromises();
      expect(form(wrapper).find('textarea').element.value).toBe('Texto');
    });
  });
});
