import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { useRoute } from 'vue-router';
import TwilioVoiceMenusAPI from 'dashboard/api/twilioVoiceMenus';
import MenuForm from '../MenuForm.vue';

const push = vi.fn();
vi.mock('vue-router', () => ({
  useRoute: vi.fn(),
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/components/widgets/BackButton.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));
const teams = ref([{ id: 7, name: 'Suporte' }]);
const agents = ref([{ id: 3, name: 'Ana', available_name: 'Ana' }]);
const dispatch = vi.fn().mockResolvedValue(true);
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: name => (name === 'teams/getTeams' ? teams : agents),
}));
const alert = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: text => alert(text) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/twilioVoiceMenus', () => ({
  default: { get: vi.fn(), createMenu: vi.fn(), updateMenu: vi.fn() },
}));

const saved = {
  id: 4,
  name: '[TESTE] Principal',
  greeting: 'Para suporte, digite 2.',
  timeout_seconds: 6,
  max_attempts: 2,
  options: [{ digit: '2', label: 'Suporte', action: 'team', target_id: 7 }],
  fallback: { action: 'inbox', target_id: null, message: '' },
  inboxes: [],
};
const other = { ...saved, id: 5, name: '[TESTE] Outro', options: [] };

const load = async (params = {}) => {
  useRoute.mockReturnValue({ params });
  const wrapper = mount(MenuForm, {
    global: { stubs: { 'woot-loading-state': true } },
  });
  await flushPromises();
  return wrapper;
};
const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const submit = async wrapper => {
  await byTest(wrapper, 'call-menu-form').trigger('submit');
  await flushPromises();
};

describe('MenuForm', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    TwilioVoiceMenusAPI.get.mockResolvedValue({
      data: { payload: [saved, other] },
    });
    TwilioVoiceMenusAPI.createMenu.mockResolvedValue({ data: {} });
    TwilioVoiceMenusAPI.updateMenu.mockResolvedValue({ data: {} });
  });

  it('opens with nothing chosen and refuses an empty menu', async () => {
    const wrapper = await load();
    const action = byTest(wrapper, 'call-menu-step-action');
    expect(action.element.value).toBe('');
    expect(byTest(wrapper, 'call-menu-order-note').exists()).toBe(true);

    await submit(wrapper);
    expect(TwilioVoiceMenusAPI.createMenu).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('CALL_MENUS.ERRORS.NAME');
    expect(wrapper.text()).toContain('CALL_MENUS.ERRORS.ACTION');
  });

  it('creates a menu that opens another one and goes back to the list', async () => {
    const wrapper = await load();
    await wrapper.find('#call-menu-name').setValue('[TESTE] Novo');
    await wrapper.find('#call-menu-greeting').setValue('Digite 1.');
    const [optionAction, fallbackAction] = wrapper.findAll(
      '[data-test-id="call-menu-step-action"]'
    );
    await wrapper.find('[id$="-label"]').setValue('Mais');
    await optionAction.setValue('menu');
    const target = byTest(wrapper, 'call-menu-step-target');
    expect(target.element.value).toBe('');
    expect(target.findAll('option').map(o => o.text())).toContain(
      '[TESTE] Outro'
    );
    await target.setValue('5');
    await fallbackAction.setValue('inbox');

    await submit(wrapper);
    expect(TwilioVoiceMenusAPI.createMenu).toHaveBeenCalledWith(
      expect.objectContaining({
        name: '[TESTE] Novo',
        options: [
          {
            digit: '1',
            label: 'Mais',
            action: 'menu',
            target_id: 5,
            message: '',
          },
        ],
        fallback: { action: 'inbox', target_id: null, message: '' },
      })
    );
    expect(alert).toHaveBeenCalledWith('CALL_MENUS.FORM.CREATED');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_call_menus',
      params: undefined,
    });
  });

  it('edits a saved menu and shows a taken name', async () => {
    TwilioVoiceMenusAPI.updateMenu.mockRejectedValue({
      response: { data: { codes: ['name.taken'] } },
    });
    const wrapper = await load({ menuId: '4' });
    expect(wrapper.find('#call-menu-name').element.value).toBe(
      '[TESTE] Principal'
    );
    // The menu does not offer itself as a submenu.
    await byTest(wrapper, 'call-menu-step-action').setValue('menu');
    expect(
      byTest(wrapper, 'call-menu-step-target')
        .findAll('option')
        .map(o => o.text())
    ).not.toContain('[TESTE] Principal');
    await byTest(wrapper, 'call-menu-step-action').setValue('team');
    await byTest(wrapper, 'call-menu-step-target').setValue('7');

    await submit(wrapper);
    expect(TwilioVoiceMenusAPI.updateMenu).toHaveBeenCalledWith(
      4,
      expect.objectContaining({ timeout_seconds: 6, max_attempts: 2 })
    );
    expect(wrapper.text()).toContain('CALL_MENUS.ERRORS.NAME_TAKEN');
    expect(push).not.toHaveBeenCalled();
  });

  it('adds and removes keys without repeating one', async () => {
    const wrapper = await load();
    await byTest(wrapper, 'call-menu-add-option').trigger('click');
    const digits = wrapper.findAll('[data-test-id="call-menu-option-digit"]');
    expect(digits.map(select => select.element.value)).toEqual(['1', '2']);
    const disabled = digits[1]
      .findAll('option')
      .filter(o => o.attributes('disabled') !== undefined)
      .map(o => o.text());
    expect(disabled).toContain('1');

    await wrapper
      .findAll('[data-test-id="call-menu-option-remove"]')[0]
      .trigger('click');
    expect(wrapper.findAll('[data-test-id="call-menu-option"]')).toHaveLength(
      1
    );
  });

  it('says when the menu no longer exists', async () => {
    const wrapper = await load({ menuId: '99' });
    expect(byTest(wrapper, 'call-menu-not-found').exists()).toBe(true);
  });
});
