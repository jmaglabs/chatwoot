import { mount, flushPromises } from '@vue/test-utils';
import { ref } from 'vue';
import BotPrivateNotesSetting from '../BotPrivateNotesSetting.vue';

const useAlert = vi.fn();
const updateAccount = vi.fn();
const currentAccount = ref({ id: 1, settings: {} });

vi.mock('dashboard/composables', () => ({
  useAlert: (...args) => useAlert(...args),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount, updateAccount }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountSetting = () => mount(BotPrivateNotesSetting);
const switchOf = wrapper =>
  wrapper.find('[data-testid="bot-private-notes-switch"]');

describe('BotPrivateNotesSetting', () => {
  beforeEach(() => {
    useAlert.mockReset();
    updateAccount.mockReset();
    currentAccount.value = { id: 1, settings: {} };
  });

  it('is on when the account never set the option', () => {
    const wrapper = mountSetting();

    expect(switchOf(wrapper).attributes('aria-checked')).toBe('true');
    expect(wrapper.text()).toContain('AGENT_BOTS.PRIVATE_NOTES.TITLE');
    expect(wrapper.text()).toContain('AGENT_BOTS.PRIVATE_NOTES.DESCRIPTION_ON');
  });

  it('shows off when the account turned it off', () => {
    currentAccount.value = {
      id: 1,
      settings: { bots_read_private_notes: false },
    };
    const wrapper = mountSetting();

    expect(switchOf(wrapper).attributes('aria-checked')).toBe('false');
    expect(wrapper.text()).toContain(
      'AGENT_BOTS.PRIVATE_NOTES.DESCRIPTION_OFF'
    );
  });

  it('saves the new value without the page loader', async () => {
    updateAccount.mockImplementation(async data => {
      currentAccount.value = { id: 1, settings: { ...data } };
    });
    const wrapper = mountSetting();

    await switchOf(wrapper).trigger('click');
    await flushPromises();

    expect(updateAccount).toHaveBeenCalledWith(
      { bots_read_private_notes: false },
      { silent: true }
    );
    expect(useAlert).toHaveBeenCalledWith('AGENT_BOTS.PRIVATE_NOTES.SUCCESS');
    expect(switchOf(wrapper).attributes('aria-checked')).toBe('false');
  });

  it('goes back to the saved value when saving fails', async () => {
    updateAccount.mockRejectedValue(new Error('boom'));
    const wrapper = mountSetting();

    await switchOf(wrapper).trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('AGENT_BOTS.PRIVATE_NOTES.ERROR');
    expect(switchOf(wrapper).attributes('aria-checked')).toBe('true');
  });
});
