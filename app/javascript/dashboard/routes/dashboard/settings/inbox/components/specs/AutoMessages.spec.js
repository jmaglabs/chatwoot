import { mount, flushPromises } from '@vue/test-utils';
import AutoMessages from '../AutoMessages.vue';

const { alert, dispatch } = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));

const inbox = (overrides = {}) => ({
  id: 7,
  greeting_enabled: true,
  greeting_message: 'Olá!',
  working_hours_enabled: false,
  auto_reply_time_zone: 'America/Sao_Paulo',
  auto_reply_settings: {
    away_now: false,
    away_message: 'Sem atendimento agora.',
    greeting_resend_days: 14,
    ai_informs: true,
    periods: [
      {
        starts_at: '2026-12-24T18:00',
        ends_at: '2026-12-26T08:00',
        message: 'Recesso de Natal',
      },
    ],
  },
  ...overrides,
});

const hoursError = { value: false };
// The business hours section saves with the rest of the tab (buildPayload).
const WeeklyAvailability = {
  name: 'WeeklyAvailability',
  template: '<div data-test-id="hours-section" />',
  computed: {
    hasError: () => hoursError.value,
  },
  methods: {
    buildPayload: () => ({
      working_hours_enabled: true,
      out_of_office_message: 'Fora do horário.',
      working_hours: [],
      timezone: 'America/Sao_Paulo',
    }),
  },
};

const mountIt = (props = {}) =>
  mount(AutoMessages, {
    props: { inbox: inbox(), showAi: true, ...props },
    global: { stubs: { SettingsToggleSection: false, WeeklyAvailability } },
  });

const save = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

describe('AutoMessages', () => {
  beforeEach(() => {
    dispatch.mockReset();
    dispatch.mockResolvedValue({});
    alert.mockReset();
    hoursError.value = false;
  });

  it('shows the saved greeting, resend days and periods', () => {
    const wrapper = mountIt();

    expect(
      wrapper.get('[data-test-id="auto-messages-greeting"]').element.value
    ).toBe('Olá!');
    expect(
      wrapper.get('[data-test-id="auto-messages-resend"]').element.value
    ).toBe('14');
    expect(
      wrapper.findAll('[data-test-id="auto-messages-period"]')
    ).toHaveLength(1);
  });

  it('saves the greeting, the business hours and the away settings together', async () => {
    const wrapper = mountIt();
    await wrapper
      .get('[data-test-id="auto-messages-away-message"]')
      .setValue('  Voltamos segunda.  ');
    await wrapper.get('[data-test-id="auto-messages-resend"]').setValue('');

    await save(wrapper);

    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 7,
      formData: false,
      greeting_enabled: true,
      greeting_message: 'Olá!',
      working_hours_enabled: true,
      out_of_office_message: 'Fora do horário.',
      working_hours: [],
      timezone: 'America/Sao_Paulo',
      auto_reply_settings: {
        away_now: false,
        away_message: 'Voltamos segunda.',
        greeting_resend_days: null,
        ai_informs: true,
        periods: [
          {
            starts_at: '2026-12-24T18:00',
            ends_at: '2026-12-26T08:00',
            message: 'Recesso de Natal',
          },
        ],
      },
      channel: {},
    });
    expect(alert).toHaveBeenCalled();
  });

  it('does not save a period without dates', async () => {
    const wrapper = mountIt();
    await wrapper
      .get('[data-test-id="auto-messages-add-period"]')
      .trigger('click');

    expect(
      wrapper.findAll('[data-test-id="auto-messages-period"]')
    ).toHaveLength(2);
    await save(wrapper);

    expect(dispatch).not.toHaveBeenCalled();
  });

  it('starts empty for an inbox that never saved these settings', () => {
    const wrapper = mountIt({
      inbox: inbox({ auto_reply_settings: undefined, greeting_enabled: false }),
    });

    expect(
      wrapper.find('[data-test-id="auto-messages-no-periods"]').exists()
    ).toBe(true);
    expect(
      wrapper.find('[data-test-id="auto-messages-greeting"]').exists()
    ).toBe(false);
  });

  it('hides the AI option when the AI agents module is off', () => {
    const on = mountIt();
    const off = mountIt({ showAi: false });

    expect(on.text()).toContain('INBOX_MGMT.AUTO_MESSAGES.AI.TOGGLE');
    expect(off.text()).not.toContain('INBOX_MGMT.AUTO_MESSAGES.AI.TOGGLE');
  });

  it('tells how the messages go on the channel of the inbox', () => {
    const email = mountIt({ inbox: inbox({ channel_type: 'Channel::Email' }) });
    const widget = mountIt({
      inbox: inbox({ channel_type: 'Channel::WebWidget' }),
    });

    expect(
      email.get('[data-test-id="auto-messages-delivery"]').text()
    ).toContain('INBOX_MGMT.AUTO_MESSAGES.DELIVERY.EMAIL');
    expect(
      widget.get('[data-test-id="auto-messages-delivery"]').text()
    ).toContain('INBOX_MGMT.AUTO_MESSAGES.DELIVERY.WEB');
  });

  it('keeps only the business hours on a voice inbox, which sends no messages', () => {
    const wrapper = mountIt({
      inbox: inbox({ channel_type: 'Channel::TwilioVoice' }),
    });

    expect(
      wrapper.get('[data-test-id="auto-messages-delivery"]').text()
    ).toContain('INBOX_MGMT.AUTO_MESSAGES.DELIVERY.VOICE');
    expect(wrapper.find('[data-test-id="hours-section"]').exists()).toBe(true);
    expect(
      wrapper.find('[data-test-id="auto-messages-greeting"]').exists()
    ).toBe(false);
    expect(
      wrapper.find('[data-test-id="auto-messages-away-message"]').exists()
    ).toBe(false);
    expect(wrapper.text()).not.toContain('INBOX_MGMT.AUTO_MESSAGES.AI.TOGGLE');
  });

  it('does not save while the business hours have an error', async () => {
    hoursError.value = true;
    const wrapper = mountIt();

    await save(wrapper);

    expect(dispatch).not.toHaveBeenCalled();
  });
});
