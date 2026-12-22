import { flushPromises, mount } from '@vue/test-utils';
import TwilioVoiceMenusAPI from 'dashboard/api/twilioVoiceMenus';
import TwilioVoiceMenuSettings from './TwilioVoiceMenuSettings.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
const dispatch = vi.fn();
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
const alert = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: text => alert(text) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/twilioVoiceMenus', () => ({
  default: { get: vi.fn() },
}));

const inbox = (settings = {}, extra = {}) => ({
  id: 12,
  working_hours_enabled: true,
  menu_settings: {
    menu_id: null,
    after_hours: 'same',
    after_hours_menu_id: null,
    after_hours_message: '',
    ...settings,
  },
  ...extra,
});

const load = async props => {
  const wrapper = mount(TwilioVoiceMenuSettings, {
    props: { inbox: props },
    global: { stubs: { 'router-link': { template: '<a><slot /></a>' } } },
  });
  await flushPromises();
  return wrapper;
};
const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const save = async wrapper => {
  await byTest(wrapper, 'twilio-voice-menu-form').trigger('submit');
  await flushPromises();
};

describe('TwilioVoiceMenuSettings', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    dispatch.mockResolvedValue({});
    TwilioVoiceMenusAPI.get.mockResolvedValue({
      data: {
        payload: [
          { id: 1, name: '[TESTE] Dia' },
          { id: 2, name: '[TESTE] Noite' },
        ],
      },
    });
  });

  it('is off by default and says that calls work as today', async () => {
    const wrapper = await load(inbox());
    expect(byTest(wrapper, 'twilio-voice-menu-select').element.value).toBe('');
    expect(byTest(wrapper, 'twilio-voice-menu-order').text()).toBe(
      'CALL_MENUS.INBOX.ORDER_OFF'
    );
    expect(byTest(wrapper, 'twilio-voice-menu-after-hours-same').exists()).toBe(
      false
    );
  });

  it('turns a menu on with another menu after hours', async () => {
    const wrapper = await load(inbox());
    await byTest(wrapper, 'twilio-voice-menu-select').setValue('1');
    expect(byTest(wrapper, 'twilio-voice-menu-order').text()).toBe(
      'CALL_MENUS.INBOX.ORDER_ON'
    );
    await wrapper.find('input[value="menu"]').setValue(true);
    const afterHoursMenu = byTest(
      wrapper,
      'twilio-voice-menu-after-hours-select'
    );
    expect(afterHoursMenu.element.value).toBe('');

    await save(wrapper);
    expect(dispatch).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'CALL_MENUS.INBOX.ERRORS.AFTER_HOURS_MENU'
    );

    await afterHoursMenu.setValue('2');
    await save(wrapper);
    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 12,
      formData: false,
      channel: {
        menu_settings: {
          menu_id: 1,
          after_hours: 'menu',
          after_hours_menu_id: 2,
          after_hours_message: '',
          no_answer: 'missed',
          no_answer_message: '',
        },
      },
    });
    expect(alert).toHaveBeenCalledWith('CALL_MENUS.INBOX.SAVED');
  });

  it('saves an after-hours message and warns when the hours are off', async () => {
    const wrapper = await load(
      inbox(
        { menu_id: 1, after_hours: 'message', after_hours_message: 'Fechado' },
        { working_hours_enabled: false }
      )
    );
    expect(byTest(wrapper, 'twilio-voice-menu-hours-off').exists()).toBe(true);
    await save(wrapper);
    expect(dispatch.mock.calls[0][1].channel.menu_settings).toEqual({
      menu_id: 1,
      after_hours: 'message',
      after_hours_menu_id: null,
      after_hours_message: 'Fechado',
      no_answer: 'missed',
      no_answer_message: '',
    });
  });

  it('records a voicemail when nobody answers', async () => {
    const wrapper = await load(inbox({ menu_id: 1 }));
    const missed = byTest(wrapper, 'twilio-voice-menu-no-answer-missed');
    expect(missed.element.checked).toBe(true);
    expect(byTest(wrapper, 'twilio-voice-menu-no-answer-text').exists()).toBe(
      false
    );
    await byTest(wrapper, 'twilio-voice-menu-no-answer-voicemail').setValue(
      true
    );
    await wrapper.find('textarea').setValue('  Deixe o recado  ');
    await save(wrapper);
    expect(dispatch.mock.calls[0][1].channel.menu_settings).toMatchObject({
      no_answer: 'voicemail',
      no_answer_message: 'Deixe o recado',
    });
  });

  it('hides the no-answer choice while the menu is off', async () => {
    const wrapper = await load(inbox());
    expect(byTest(wrapper, 'twilio-voice-menu-no-answer').exists()).toBe(false);
  });

  it('turns the menu off', async () => {
    const wrapper = await load(inbox({ menu_id: 2 }));
    await byTest(wrapper, 'twilio-voice-menu-select').setValue('');
    await save(wrapper);
    expect(dispatch.mock.calls[0][1].channel.menu_settings.menu_id).toBeNull();
  });
});
