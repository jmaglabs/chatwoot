import { ref } from 'vue';
import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import ConnectionCard from '../../googleBusiness/components/ConnectionCard.vue';
import InboxList from '../Index.vue';

const isAdmin = ref(true);
const inboxes = ref([]);
const uiFlags = ref({ isFetching: false });

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
  useMapGetter: () => inboxes,
  useStoreGetters: () => ({
    'inboxes/getUIFlags': uiFlags,
  }),
}));
vi.mock('dashboard/api/googleBusiness', () => ({
  default: { getSettings: vi.fn() },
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

const mountPage = async (data = { connected: false, profiles: [] }) => {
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
const connected = { connected: true, token_status: 'ok', profiles: [] };
const card = wrapper => wrapper.find('[data-testid="google-business-card"]');
const search = (wrapper, text) =>
  wrapper.find('[data-testid="search"]').setValue(text);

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

    expect(card(wrapper).exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Google Business');
    expect(wrapper.text()).toContain('1 conexão');
  });

  it('is a connection of the list once connected, even without any inbox', async () => {
    inboxes.value = [];
    const wrapper = await mountPage(connected);

    expect(wrapper.text()).toContain('1 conexão');
    expect(wrapper.text()).not.toContain('Esta conta ainda não tem conexões.');
    expect(card(wrapper).findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'google_business_settings',
    });
  });

  it('counts only after the inboxes have arrived', async () => {
    inboxes.value = [];
    uiFlags.value = { isFetching: true };
    const wrapper = await mountPage(connected);
    expect(wrapper.text()).not.toContain('1 conexão');

    inboxes.value = [
      { id: 1, name: 'Loja Exemplo', channel_type: 'Channel::WebWidget' },
    ];
    uiFlags.value = { isFetching: false };
    await flushPromises();
    expect(wrapper.text()).toContain('2 conexões');
  });

  it('tells that the account has no connections', async () => {
    inboxes.value = [];

    expect((await mountPage()).text()).toContain(
      'Esta conta ainda não tem conexões.'
    );
  });

  it('keeps the row when a later load fails', async () => {
    const wrapper = await mountPage(connected);
    GoogleBusinessAPI.getSettings.mockRejectedValue(new Error('offline'));
    wrapper.findComponent(ConnectionCard).vm.$.a?.forEach(hook => hook());
    await flushPromises();

    expect(GoogleBusinessAPI.getSettings).toHaveBeenCalledTimes(2);
    expect(card(wrapper).exists()).toBe(true);
  });

  it.each([
    [1, 'Conectado, com 1 perfil.'],
    [2, 'Conectado, com 2 perfis.'],
    [0, 'Conectado. Falta escolher os perfis.'],
  ])('counts the profiles in use: %s', async (count, text) => {
    const wrapper = await mountPage({
      connected: true,
      token_status: 'ok',
      profiles: Array.from({ length: count }, (_, id) => ({ id })),
    });

    expect(card(wrapper).text()).toContain(text);
    expect(card(wrapper).find('button[aria-label="Gerenciar"]').exists()).toBe(
      true
    );
  });

  it('warns that Google refused the access', async () => {
    const wrapper = await mountPage({
      connected: true,
      token_status: 'invalid',
      profiles: [],
    });

    expect(card(wrapper).text()).toContain('Conecte de novo');
  });

  it('is only for administrators', async () => {
    isAdmin.value = false;

    expect(card(await mountPage()).exists()).toBe(false);
    expect(GoogleBusinessAPI.getSettings).not.toHaveBeenCalled();
  });

  it('follows the search', async () => {
    const wrapper = await mountPage(connected);

    await search(wrapper, 'google');
    expect(card(wrapper).element.style.display).toBe('');
    expect(wrapper.text()).not.toContain('Nenhuma conexão encontrada');
    expect(wrapper.text()).not.toContain('Loja Exemplo');

    await search(wrapper, 'loja');
    expect(card(wrapper).element.style.display).toBe('none');
    expect(wrapper.text()).toContain('Loja Exemplo');

    await search(wrapper, 'outra');
    expect(wrapper.text()).toContain('Nenhuma conexão encontrada');
  });
});
