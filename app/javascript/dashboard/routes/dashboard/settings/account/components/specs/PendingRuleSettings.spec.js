import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import PendingRuleSettings from '../PendingRuleSettings.vue';

vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const updateAccount = vi.fn();

const mountSettings = (settings = {}) => {
  const currentAccount = ref({ id: 1, settings });
  useAccount.mockReturnValue({ currentAccount, updateAccount });
  return mount(PendingRuleSettings);
};

const switchOf = wrapper => wrapper.find('[data-testid="pending-rule-switch"]');

describe('PendingRuleSettings', () => {
  beforeEach(() => {
    updateAccount.mockReset();
    useAlert.mockReset();
  });

  it('starts off and shows what the account saved', () => {
    expect(switchOf(mountSettings()).attributes('aria-checked')).toBe('false');
    expect(
      switchOf(mountSettings({ new_conversations_pending: true })).attributes(
        'aria-checked'
      )
    ).toBe('true');
  });

  it('turns the rule on', async () => {
    updateAccount.mockResolvedValue();
    const wrapper = mountSettings();

    await switchOf(wrapper).trigger('click');
    await flushPromises();

    expect(updateAccount).toHaveBeenCalledWith(
      { new_conversations_pending: true },
      { silent: true }
    );
    expect(useAlert).toHaveBeenCalledWith(
      'GENERAL_SETTINGS.FORM.PENDING_RULE.API.SUCCESS'
    );
  });

  it('goes back to the saved choice when saving fails', async () => {
    updateAccount.mockRejectedValue(new Error('offline'));
    const wrapper = mountSettings();

    await switchOf(wrapper).trigger('click');
    await flushPromises();

    expect(switchOf(wrapper).attributes('aria-checked')).toBe('false');
    expect(useAlert).toHaveBeenCalledWith(
      'GENERAL_SETTINGS.FORM.PENDING_RULE.API.ERROR'
    );
  });
});
