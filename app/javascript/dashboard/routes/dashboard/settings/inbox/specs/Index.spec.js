import { ref } from 'vue';
import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import InboxList from '../Index.vue';

const isAdmin = ref(true);
const inboxes = ref([]);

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
    'inboxes/getUIFlags': { value: { isFetching: false } },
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
      '<input data-testid="search" :value="searchQuery" @input="$emit(\'update:searchQuery\', $event.target.value)" />',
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
const card = wrapper => wrapper.find('[data-testid="google-business-card"]');
const search = (wrapper, text) =>
  wrapper.find('[data-testid="search"]').setValue(text);

describe('Conexões: Google Business', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    isAdmin.value = true;
    inboxes.value = [
      { id: 1, name: 'Loja Exemplo', channel_type: 'Channel::WebWidget' },
    ];
  });

  it('shows the way to connect, even without any inbox', async () => {
    inboxes.value = [];
    const wrapper = await mountPage();

    expect(card(wrapper).text()).toContain('Não conectado.');
    expect(card(wrapper).findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'google_business_settings',
    });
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
    expect(card(wrapper).text()).toContain('Gerenciar');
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
    const wrapper = await mountPage();

    await search(wrapper, 'google');
    expect(card(wrapper).exists()).toBe(true);
    expect(wrapper.text()).not.toContain('Loja Exemplo');

    await search(wrapper, 'loja');
    expect(card(wrapper).exists()).toBe(false);
    expect(wrapper.text()).toContain('Loja Exemplo');
  });
});
