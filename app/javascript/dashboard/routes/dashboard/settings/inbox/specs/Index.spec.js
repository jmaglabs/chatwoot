import { ref } from 'vue';
import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import { login, settings, store } from '../../googleBusiness/specs/fixtures';
import InboxList from '../Index.vue';

const isAdmin = ref(true);
const inboxes = ref([]);
const uiFlags = ref({ isFetching: false });

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
  useMapGetter: () => inboxes,
  useStoreGetters: () => ({
    'inboxes/getUIFlags': uiFlags,
  }),
}));
vi.mock('dashboard/api/googleBusiness', () => ({
  default: { getSettings: vi.fn(), removeProfile: vi.fn() },
}));
vi.mock('dashboard/api/metaCapi', () => ({
  default: { getSettings: vi.fn() },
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
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['searchQuery'],
    emits: ['update:searchQuery'],
    template:
      '<div><input data-testid="search" :value="searchQuery" @input="$emit(\'update:searchQuery\', $event.target.value)" /><slot name="count" /></div>',
  },
}));

withFullI18n('pt_BR');

const mountPage = async (data = settings()) => {
  GoogleBusinessAPI.getSettings.mockResolvedValue({ data });
  const wrapper = mount(InboxList, {
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        ChannelName: true,
        ChannelIcon: true,
        WootConfirmDeleteModal: true,
      },
      directives: { tooltip: () => {} },
    },
  });
  await flushPromises();
  return wrapper;
};
const rows = wrapper => wrapper.findAll('[data-testid="google-business-row"]');
const problem = wrapper =>
  wrapper.find('[data-testid="google-business-row-problem"]');
const search = (wrapper, text) =>
  wrapper.find('[data-testid="search"]').setValue(text);
const names = wrapper =>
  wrapper.findAll('.text-heading-3').map(name => name.text());

describe('Conexões: Google Business', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    isAdmin.value = true;
    uiFlags.value = { isFetching: false };
    inboxes.value = [
      { id: 1, name: 'Loja Exemplo', channel_type: 'Channel::WebWidget' },
    ];
  });

  it('is not in the list before it is connected', async () => {
    const wrapper = await mountPage();

    expect(rows(wrapper)).toHaveLength(0);
    expect(wrapper.text()).not.toContain('Google Business');
    expect(wrapper.text()).toContain('1 conexão');
  });

  it('has one row for each profile, among the others by name', async () => {
    const wrapper = await mountPage(
      settings([
        login({
          profiles: [
            store({ title: 'Zebra' }),
            store({ id: 4, title: 'Açaí', address: null }),
          ],
        }),
        login({ id: 8, profiles: [store({ id: 5, title: 'Mercado' })] }),
      ])
    );

    expect(names(wrapper)).toEqual([
      'Açaí',
      'Loja Exemplo',
      'Mercado',
      'Zebra',
    ]);
    expect(wrapper.text()).toContain('4 conexões');
    expect(rows(wrapper)[2].text()).toMatch(
      /Google Business\s*·\s*Rua Exemplo, 1/
    );
    expect(rows(wrapper)[0].text()).not.toContain('·');
    expect(problem(wrapper).exists()).toBe(false);
  });

  it('opens the reviews and the settings of that profile', async () => {
    const wrapper = await mountPage(settings([login()]));
    const links = rows(wrapper)[0].findAllComponents(RouterLinkStub);

    expect(links.map(link => link.props('to'))).toEqual([
      { name: 'google_business_reviews', params: {}, query: { profile: 3 } },
      {
        name: 'google_business_profile',
        params: { profileId: 3 },
        query: undefined,
      },
    ]);
  });

  it('removes only the profile of the row', async () => {
    const other = store({ id: 4, title: 'Loja Dois' });
    GoogleBusinessAPI.removeProfile.mockResolvedValue({
      data: settings([login({ profiles: [other] })]),
    });
    const wrapper = await mountPage(
      settings([login({ profiles: [store(), other] })])
    );
    await rows(wrapper)[1]
      .find('[data-testid="google-business-row-remove"]')
      .trigger('click');
    const dialog = wrapper.findComponent({ name: 'Dialog' });
    expect(dialog.props('title')).toBe('Remover Loja Um?');
    expect(GoogleBusinessAPI.removeProfile).not.toHaveBeenCalled();

    dialog.vm.$emit('confirm');
    await flushPromises();
    expect(GoogleBusinessAPI.removeProfile).toHaveBeenCalledWith(3);
    expect(names(wrapper)).toEqual(['Loja Dois', 'Loja Exemplo']);
  });

  it.each([
    [{}, 'Falta escolher os perfis'],
    [{ token_status: 'invalid' }, 'Conecte de novo'],
  ])(
    'has a row without a profile only to finish a login: %j',
    async (over, text) => {
      inboxes.value = [];
      const wrapper = await mountPage(
        settings([login({ profiles: [], ...over })])
      );

      expect(names(wrapper)).toEqual(['Pessoa Google']);
      expect(problem(wrapper).text()).toContain(text);
      expect(wrapper.text()).toContain('1 conexão');
      expect(
        rows(wrapper)[0]
          .findAllComponents(RouterLinkStub)
          .map(link => link.props('to'))
      ).toEqual([
        { name: 'google_business_settings', params: {}, query: { login: 7 } },
      ]);
    }
  );

  it('warns in the row that the login fell or lost the profile', async () => {
    const fallen = await mountPage(
      settings([login({ token_status: 'invalid' })])
    );
    expect(problem(fallen).text()).toContain('Conecte de novo');

    const lost = await mountPage(
      settings([login({ profiles: [store({ lost: true })] })])
    );
    expect(problem(lost).text()).toContain('não vê mais este perfil');
  });

  it('counts only after the inboxes have arrived', async () => {
    inboxes.value = [];
    uiFlags.value = { isFetching: true };
    const wrapper = await mountPage(settings([login()]));
    expect(wrapper.text()).not.toContain('1 conexão');

    inboxes.value = [
      { id: 1, name: 'Loja Exemplo', channel_type: 'Channel::WebWidget' },
    ];
    uiFlags.value = { isFetching: false };
    await flushPromises();
    expect(wrapper.text()).toContain('2 conexões');
  });

  it('says that there are no connections when there is none', async () => {
    inboxes.value = [];

    expect((await mountPage()).text()).toContain(
      'Esta conta ainda não tem conexões.'
    );
  });

  it('keeps the rows when a later load fails', async () => {
    const wrapper = await mountPage(settings([login()]));
    GoogleBusinessAPI.getSettings.mockRejectedValue(new Error('offline'));
    wrapper.vm.$.a.forEach(hook => hook());
    await flushPromises();

    expect(GoogleBusinessAPI.getSettings).toHaveBeenCalledTimes(2);
    expect(rows(wrapper)).toHaveLength(1);
  });

  it('is only for administrators', async () => {
    isAdmin.value = false;

    expect(rows(await mountPage(settings([login()])))).toHaveLength(0);
    expect(GoogleBusinessAPI.getSettings).not.toHaveBeenCalled();
  });

  it('follows the search, by name, address and Google Business', async () => {
    inboxes.value = [
      { id: 1, name: 'Mercado', channel_type: 'Channel::WebWidget' },
    ];
    const wrapper = await mountPage(settings([login()]));

    await search(wrapper, 'google');
    expect(names(wrapper)).toEqual(['Loja Um']);
    await search(wrapper, 'rua exemplo');
    expect(names(wrapper)).toEqual(['Loja Um']);
    await search(wrapper, 'mercado');
    expect(names(wrapper)).toEqual(['Mercado']);
    await search(wrapper, 'xyz');
    expect(wrapper.text()).toContain('Nenhuma conexão encontrada');
  });
});

describe('Conexões: ads of the Instagram login', () => {
  const blocked = wrapper => wrapper.find('[data-test-id="ads-blocked"]');
  const answer = status =>
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: { ads: { login: { inbox_id: 2, status } } },
    });

  beforeEach(() => {
    vi.clearAllMocks();
    isAdmin.value = true;
    inboxes.value = [
      { id: 1, name: 'Loja Exemplo', channel_type: 'Channel::WebWidget' },
      { id: 2, name: 'Loja Insta', channel_type: 'Channel::Instagram' },
    ];
  });

  it.each(['missing', 'expired'])(
    'sends the blocked login to its connection: %s',
    async status => {
      answer(status);
      const wrapper = await mountPage();

      expect(wrapper.findAll('[data-test-id="ads-blocked"]')).toHaveLength(1);
      expect(blocked(wrapper).text()).toContain('Falta liberar os anúncios');
      expect(
        wrapper
          .findAllComponents(RouterLinkStub)
          .find(link => link.attributes('data-test-id') === 'ads-blocked')
          .props('to')
      ).toEqual({ name: 'settings_inbox_show', params: { inboxId: 2 } });
    }
  );

  it.each(['ok', 'unchecked'])('says nothing when it is %s', async status => {
    answer(status);

    expect(blocked(await mountPage()).exists()).toBe(false);
  });

  it('reads it when the inboxes arrive late', async () => {
    const list = inboxes.value;
    inboxes.value = [];
    answer('missing');
    const wrapper = await mountPage();
    expect(MetaCapiAPI.getSettings).not.toHaveBeenCalled();

    inboxes.value = list;
    await flushPromises();
    expect(blocked(wrapper).exists()).toBe(true);
  });

  it('does not ask without an Instagram inbox or for who is not an administrator', async () => {
    isAdmin.value = false;
    await mountPage();
    isAdmin.value = true;
    inboxes.value = inboxes.value.slice(0, 1);
    await mountPage();

    expect(MetaCapiAPI.getSettings).not.toHaveBeenCalled();
  });
});

describe('Conexões: email fetch that keeps failing', () => {
  const failing = wrapper =>
    wrapper.findAll('[data-test-id="email-sync-failing"]');

  beforeEach(() => {
    vi.clearAllMocks();
    isAdmin.value = true;
    inboxes.value = [
      { id: 1, name: 'Contato', channel_type: 'Channel::Email' },
      {
        id: 2,
        name: 'Vendas',
        channel_type: 'Channel::Email',
        imap_sync_error: 'server',
      },
    ];
  });

  it('warns in the row and sends to the settings of that inbox', async () => {
    const wrapper = await mountPage();

    expect(failing(wrapper)).toHaveLength(1);
    expect(failing(wrapper)[0].text()).toBe(
      'Os e-mails novos não estão chegando. Abra para ver o motivo.'
    );
    expect(
      wrapper
        .findAllComponents(RouterLinkStub)
        .find(link => link.attributes('data-test-id') === 'email-sync-failing')
        .props('to')
    ).toEqual({ name: 'settings_inbox_show', params: { inboxId: 2 } });
  });

  it('warns about a new sign in only while the inbox waits for it', async () => {
    inboxes.value = [
      {
        id: 3,
        name: 'Suporte',
        channel_type: 'Channel::Email',
        imap_sync_error: 'reauthorization',
        reauthorization_required: true,
      },
      {
        id: 4,
        name: 'Financeiro',
        channel_type: 'Channel::Email',
        imap_sync_error: 'reauthorization',
        reauthorization_required: false,
      },
    ];

    expect(failing(await mountPage())).toHaveLength(1);
  });
});
