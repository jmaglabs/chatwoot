import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import LeadTemperatureSettings from './LeadTemperatureSettings.vue';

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
  const wrapper = mount(LeadTemperatureSettings);
  await wrapper
    .get('[data-testid="lead-temperature-settings"]')
    .trigger('click');
  return wrapper;
};

const field = (wrapper, name) =>
  wrapper.get(`[data-testid="lead-temperature-${name}"] input`);

describe('LeadTemperatureSettings', () => {
  beforeEach(() => vi.clearAllMocks());

  it('opens with the defaults: on, 3 and 7 days', async () => {
    const wrapper = await mountSettings();

    expect(mocks.open).toHaveBeenCalled();
    expect(field(wrapper, 'hot-days').element.value).toBe('3');
    expect(field(wrapper, 'warm-days').element.value).toBe('7');
    expect(
      wrapper
        .get('[data-testid="lead-temperature-enabled"]')
        .attributes('aria-checked')
    ).toBe('true');
  });

  it('shows what the account saved and saves the change', async () => {
    mocks.updateAccount.mockResolvedValue();
    const wrapper = await mountSettings({
      lead_temperature_auto: false,
      lead_temperature_hot_days: 2,
      lead_temperature_warm_days: 10,
    });

    expect(field(wrapper, 'hot-days').element.value).toBe('2');
    await wrapper
      .get('[data-testid="lead-temperature-enabled"]')
      .trigger('click');
    await field(wrapper, 'warm-days').setValue('14');
    await wrapper.get('[data-testid="confirm"]').trigger('click');
    await flushPromises();

    expect(mocks.updateAccount).toHaveBeenCalledWith(
      {
        lead_temperature_auto: true,
        lead_temperature_hot_days: 2,
        lead_temperature_warm_days: 14,
      },
      { silent: true }
    );
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_LEADS.AUTO_TEMPERATURE.SAVED'
    );
    expect(mocks.close).toHaveBeenCalled();
  });

  it('does not save values out of range', async () => {
    const wrapper = await mountSettings();

    await field(wrapper, 'hot-days').setValue('91');
    expect(wrapper.text()).toContain('CRM_LEADS.AUTO_TEMPERATURE.HOT_ERROR');
    expect(
      wrapper.get('[data-testid="confirm"]').attributes('disabled')
    ).toBeDefined();

    await field(wrapper, 'hot-days').setValue('3');
    await field(wrapper, 'warm-days').setValue('0');
    expect(wrapper.text()).toContain('CRM_LEADS.AUTO_TEMPERATURE.WARM_ERROR');
    await wrapper.get('[data-testid="confirm"]').trigger('click');
    expect(mocks.updateAccount).not.toHaveBeenCalled();
  });

  it('tells when the save failed and keeps the dialog open', async () => {
    mocks.updateAccount.mockRejectedValue(new Error('nope'));
    const wrapper = await mountSettings();

    await wrapper.get('[data-testid="confirm"]').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_LEADS.AUTO_TEMPERATURE.ERROR'
    );
    expect(mocks.close).not.toHaveBeenCalled();
  });
});
