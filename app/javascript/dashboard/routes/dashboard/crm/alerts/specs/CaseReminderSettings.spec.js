import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import CaseReminderSettings from '../CaseReminderSettings.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  updateAccount: vi.fn(),
  account: null,
  open: vi.fn(),
  close: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    currentAccount: mocks.account,
    updateAccount: mocks.updateAccount,
  }),
}));
// The real dialog needs <dialog>.showModal, which jsdom does not have.
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: [
      'title',
      'description',
      'confirmButtonLabel',
      'disableConfirmButton',
      'isLoading',
    ],
    emits: ['confirm'],
    setup(_props, { expose }) {
      expose({ open: mocks.open, close: mocks.close });
    },
    template:
      '<section><slot /><button data-testid="confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></section>',
  },
}));

const mountSettings = async (settings = {}) => {
  mocks.account = ref({ id: 1, settings });
  const wrapper = mount(CaseReminderSettings);
  await wrapper.get('[data-testid="crm-case-reminders"]').trigger('click');
  return wrapper;
};

const field = (wrapper, name) =>
  wrapper.get(`[data-testid="crm-case-reminders-${name}"] input`);

describe('CaseReminderSettings', () => {
  it('opens with the defaults: on, every 24 hours, 3 times', async () => {
    const wrapper = await mountSettings();

    expect(mocks.open).toHaveBeenCalled();
    expect(field(wrapper, 'interval').element.value).toBe('24');
    expect(field(wrapper, 'max').element.value).toBe('3');
    expect(
      wrapper
        .get('[data-testid="crm-case-reminders-enabled"]')
        .attributes('aria-checked')
    ).toBe('true');
  });

  it('keeps its name for screen readers when a phone shows only the bell', () => {
    mocks.account = ref({ id: 1, settings: {} });
    const button = mount(CaseReminderSettings, {
      props: { iconOnPhone: true },
    }).get('[data-testid="crm-case-reminders"]');

    expect(button.text()).toBe('CRM_ALERTS.CASE_REMINDERS.BUTTON');
    expect(button.attributes('title')).toBe('CRM_ALERTS.CASE_REMINDERS.BUTTON');
    expect(button.classes().join(' ')).toContain('sr-only');
  });

  it('shows what the account saved and saves the change', async () => {
    mocks.updateAccount.mockResolvedValue();
    const wrapper = await mountSettings({
      case_reminder_enabled: false,
      case_reminder_interval_hours: 6,
      case_reminder_max: 2,
    });

    expect(field(wrapper, 'interval').element.value).toBe('6');
    await wrapper
      .get('[data-testid="crm-case-reminders-enabled"]')
      .trigger('click');
    await field(wrapper, 'max').setValue('5');
    await wrapper.get('[data-testid="confirm"]').trigger('click');
    await flushPromises();

    expect(mocks.updateAccount).toHaveBeenCalledWith(
      {
        case_reminder_enabled: true,
        case_reminder_interval_hours: 6,
        case_reminder_max: 5,
      },
      { silent: true }
    );
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.CASE_REMINDERS.SAVED');
    expect(mocks.close).toHaveBeenCalled();
  });

  it('does not save values out of range', async () => {
    const wrapper = await mountSettings();

    await field(wrapper, 'interval').setValue('200');
    expect(wrapper.text()).toContain(
      'CRM_ALERTS.CASE_REMINDERS.INTERVAL_ERROR'
    );
    expect(
      wrapper.get('[data-testid="confirm"]').attributes('disabled')
    ).toBeDefined();

    await field(wrapper, 'interval').setValue('12');
    await field(wrapper, 'max').setValue('0');
    expect(wrapper.text()).toContain('CRM_ALERTS.CASE_REMINDERS.MAX_ERROR');
    await wrapper.get('[data-testid="confirm"]').trigger('click');
    expect(mocks.updateAccount).not.toHaveBeenCalled();
  });

  it('tells when the save failed and keeps the dialog open', async () => {
    mocks.updateAccount.mockRejectedValue(new Error('nope'));
    const wrapper = await mountSettings();

    await wrapper.get('[data-testid="confirm"]').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.CASE_REMINDERS.ERROR');
    expect(mocks.close).not.toHaveBeenCalled();
  });
});
