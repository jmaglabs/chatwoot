import { flushPromises, mount } from '@vue/test-utils';
import TwilioVoiceMenusAPI from 'dashboard/api/twilioVoiceMenus';
import Index from '../Index.vue';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));
const alert = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: text => alert(text) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/twilioVoiceMenus', () => ({
  default: { get: vi.fn(), duplicate: vi.fn(), delete: vi.fn() },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: { template: '<div><slot name="actions" /></div>' },
}));
const open = vi.fn();
vi.mock('../../whatsappFlows/components/FlowActionDialog.vue', () => ({
  default: {
    props: ['texts', 'isLoading'],
    emits: ['confirm'],
    setup(_, { expose }) {
      expose({ open, close: vi.fn() });
    },
    template:
      '<div data-test-id="dialog"><p v-for="line in texts.lines" :key="line">{{ line }}</p><button data-test-id="confirm" @click="$emit(\'confirm\')" /></div>',
  },
}));

const menus = [
  {
    id: 1,
    name: '[TESTE] Principal',
    options: [{ digit: '1' }, { digit: '2' }],
    inboxes: [
      { id: 3, name: 'Fone', after_hours: false },
      { id: 4, name: 'Plantão', after_hours: true },
    ],
  },
  { id: 2, name: '[TESTE] Livre', options: [{ digit: '1' }], inboxes: [] },
];

const load = async () => {
  // Inside KeepAlive, as SettingsWrapper renders it: the list loads on activation.
  const wrapper = mount(
    { components: { Index }, template: '<KeepAlive><Index /></KeepAlive>' },
    { global: { stubs: { 'woot-loading-state': true } } }
  );
  await flushPromises();
  return wrapper;
};

describe('call menus list', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    TwilioVoiceMenusAPI.get.mockResolvedValue({ data: { payload: menus } });
    TwilioVoiceMenusAPI.duplicate.mockResolvedValue({ data: {} });
    TwilioVoiceMenusAPI.delete.mockResolvedValue({});
  });

  it('lists the menus with their keys and inboxes', async () => {
    const wrapper = await load();
    const rows = wrapper.findAll('[data-test-id="call-menus-row"]');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('[TESTE] Principal');
    expect(rows[0].text()).toContain('Fone');
    expect(rows[0].text()).toContain('CALL_MENUS.PAGE.AFTER_HOURS_TAG');
    expect(rows[1].text()).toContain('CALL_MENUS.PAGE.NOT_IN_USE');

    await rows[0].trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_call_menus_edit',
      params: { menuId: 1 },
    });
  });

  it('warns which inboxes use a menu before deleting it', async () => {
    const wrapper = await load();
    await wrapper.find('[data-test-id="call-menus-row-more"]').trigger('click');
    const items = wrapper.findAll(
      '[data-test-id="call-menus-row-menu"] button'
    );
    await items.at(-1).trigger('click');
    expect(open).toHaveBeenCalled();
    expect(wrapper.find('[data-test-id="dialog"]').text()).toContain(
      'CALL_MENUS.DELETE.IN_USE'
    );

    await wrapper.find('[data-test-id="confirm"]').trigger('click');
    await flushPromises();
    expect(TwilioVoiceMenusAPI.delete).toHaveBeenCalledWith(1);
    expect(alert).toHaveBeenCalledWith('CALL_MENUS.PAGE.DELETED');
  });

  it('duplicates a menu and reloads the list', async () => {
    const wrapper = await load();
    await wrapper.find('[data-test-id="call-menus-row-more"]').trigger('click');
    const items = wrapper.findAll(
      '[data-test-id="call-menus-row-menu"] button'
    );
    await items[1].trigger('click');
    await flushPromises();
    expect(TwilioVoiceMenusAPI.duplicate).toHaveBeenCalledWith(1);
    expect(TwilioVoiceMenusAPI.get).toHaveBeenCalledTimes(2);
  });
});
