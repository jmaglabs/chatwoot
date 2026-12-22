import { nextTick, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import ReplyRuleSettings from '../ReplyRuleSettings.vue';

vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      params === undefined ? key : `${key} ${JSON.stringify(params)}`,
  }),
}));

const updateAccount = vi.fn();

const mountSettings = (settings = {}) => {
  const currentAccount = ref({ id: 1, settings });
  useAccount.mockReturnValue({ currentAccount, updateAccount });
  return {
    wrapper: mount(ReplyRuleSettings),
    currentAccount,
  };
};

const pill = (wrapper, value) =>
  wrapper.find(`[data-testid="reply-rule-idle-${value}"]`);

describe('ReplyRuleSettings', () => {
  beforeEach(() => {
    updateAccount.mockReset();
    useAlert.mockReset();
  });

  it('starts on, with the idle time off', () => {
    const { wrapper } = mountSettings();

    expect(
      wrapper
        .find('[data-testid="reply-rule-switch"]')
        .attributes('aria-checked')
    ).toBe('true');
    expect(pill(wrapper, 'off').attributes('aria-checked')).toBe('true');
    expect(wrapper.findAll('[role="radio"]')).toHaveLength(5);
  });

  it('turns the rule off and hides the idle time', async () => {
    updateAccount.mockResolvedValue();
    const { wrapper } = mountSettings();

    await wrapper.find('[data-testid="reply-rule-switch"]').trigger('click');
    await flushPromises();

    expect(updateAccount).toHaveBeenCalledWith(
      { reply_only_assignee: false },
      { silent: true }
    );
    expect(pill(wrapper, 'off').exists()).toBe(false);
  });

  it('saves the idle time picked', async () => {
    updateAccount.mockResolvedValue();
    const { wrapper } = mountSettings({ assignee_idle_minutes: 15 });

    expect(pill(wrapper, 15).attributes('aria-checked')).toBe('true');
    await pill(wrapper, 60).trigger('click');
    await flushPromises();

    expect(updateAccount).toHaveBeenCalledWith(
      { assignee_idle_minutes: 60 },
      { silent: true }
    );
    expect(pill(wrapper, 60).attributes('aria-checked')).toBe('true');
    expect(useAlert).toHaveBeenCalledWith(
      'GENERAL_SETTINGS.FORM.REPLY_RULE.API.SUCCESS'
    );
  });

  it('goes back to the saved choice when saving fails', async () => {
    updateAccount.mockRejectedValue(new Error('offline'));
    const { wrapper } = mountSettings({ assignee_idle_minutes: 30 });

    await pill(wrapper, 120).trigger('click');
    await flushPromises();
    await nextTick();

    expect(pill(wrapper, 30).attributes('aria-checked')).toBe('true');
    expect(useAlert).toHaveBeenCalledWith(
      'GENERAL_SETTINGS.FORM.REPLY_RULE.API.ERROR'
    );
  });
});
