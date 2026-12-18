import { ref, nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import CrmReplySuggestionButton from '../CrmReplySuggestionButton.vue';
import { resetCrmReplySuggestionCache } from 'dashboard/composables/useCrmReplySuggestion';
import { BUS_EVENTS } from 'shared/constants/busEvents';

const mocks = vi.hoisted(() => ({
  getAvailability: vi.fn(),
  suggest: vi.fn(),
  emit: vi.fn(),
  alert: vi.fn(),
  accountId: null,
}));

vi.mock('dashboard/api/crmReplySuggestion', () => ({
  default: {
    getAvailability: mocks.getAvailability,
    suggest: mocks.suggest,
  },
}));
vi.mock('shared/helpers/mitt', () => ({ emitter: { emit: mocks.emit } }));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: mocks.accountId }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountButton = async (props = {}) => {
  const wrapper = mount(CrmReplySuggestionButton, {
    props: { conversationId: 7, ...props },
  });
  await flushPromises();
  return wrapper;
};

const button = wrapper => wrapper.find('[data-testid="crm-reply-suggestion"]');

describe('CrmReplySuggestionButton', () => {
  beforeEach(() => {
    resetCrmReplySuggestionCache();
    mocks.accountId = ref(1);
    mocks.getAvailability.mockReset();
    mocks.suggest.mockReset();
    mocks.emit.mockReset();
    mocks.alert.mockReset();
    mocks.getAvailability.mockResolvedValue({
      data: { available: true, reason: null },
    });
  });

  it('stays hidden while the CRM AI cannot be used', async () => {
    mocks.getAvailability.mockResolvedValue({
      data: { available: false, reason: 'no_budget' },
    });

    const wrapper = await mountButton();

    expect(button(wrapper).exists()).toBe(false);
  });

  it('stays hidden when the availability check fails', async () => {
    mocks.getAvailability.mockRejectedValue(new Error('network'));

    const wrapper = await mountButton();

    expect(button(wrapper).exists()).toBe(false);
  });

  it('checks availability once for every reply box of the conversation', async () => {
    await mountButton();
    await mountButton();

    expect(mocks.getAvailability).toHaveBeenCalledTimes(1);
    expect(mocks.getAvailability).toHaveBeenCalledWith(7);
  });

  it('checks again in another conversation, whose agent may have no key', async () => {
    mocks.getAvailability.mockImplementation(async conversationId => ({
      data: { available: conversationId === 7 },
    }));
    const wrapper = await mountButton();
    expect(button(wrapper).exists()).toBe(true);

    await wrapper.setProps({ conversationId: 8 });
    await flushPromises();
    expect(button(wrapper).exists()).toBe(false);

    await wrapper.setProps({ conversationId: 7 });
    await flushPromises();
    expect(button(wrapper).exists()).toBe(true);
    expect(mocks.getAvailability).toHaveBeenCalledTimes(2);
  });

  it('puts the draft in the editor and sends nothing', async () => {
    mocks.suggest.mockResolvedValue({ data: { content: 'Olá! Entregamos.' } });
    const wrapper = await mountButton();

    await button(wrapper).trigger('click');
    await flushPromises();

    expect(mocks.suggest).toHaveBeenCalledWith(7);
    expect(mocks.emit).toHaveBeenCalledWith(
      BUS_EVENTS.INSERT_INTO_RICH_EDITOR,
      'Olá! Entregamos.'
    );
    expect(mocks.alert).toHaveBeenCalledWith('CRM_REPLY_SUGGESTION.INSERTED');
  });

  it('drops the draft when another conversation was opened meanwhile', async () => {
    let resolve;
    mocks.suggest.mockReturnValue(
      new Promise(done => {
        resolve = done;
      })
    );
    const wrapper = await mountButton();

    await button(wrapper).trigger('click');
    await wrapper.setProps({ conversationId: 8 });
    resolve({ data: { content: 'Rascunho da conversa 7' } });
    await flushPromises();

    expect(mocks.emit).not.toHaveBeenCalled();
    expect(mocks.alert).not.toHaveBeenCalled();
  });

  it('drops a late draft or error after the button leaves the screen', async () => {
    let resolve;
    let reject;
    mocks.suggest
      .mockReturnValueOnce(
        new Promise(done => {
          resolve = done;
        })
      )
      .mockReturnValueOnce(
        new Promise((_, fail) => {
          reject = fail;
        })
      );
    const first = await mountButton();
    const second = await mountButton();

    await button(first).trigger('click');
    await button(second).trigger('click');
    first.unmount();
    second.unmount();
    resolve({ data: { content: 'Rascunho de outra tela' } });
    reject({ response: { data: { error: 'failed', reason: 'timeout' } } });
    await flushPromises();

    expect(mocks.emit).not.toHaveBeenCalled();
    expect(mocks.alert).not.toHaveBeenCalled();
  });

  it('ignores clicks while a suggestion is loading', async () => {
    mocks.suggest.mockReturnValue(new Promise(() => {}));
    const wrapper = await mountButton();

    await button(wrapper).trigger('click');
    await nextTick();
    await button(wrapper).trigger('click');

    expect(mocks.suggest).toHaveBeenCalledTimes(1);
    expect(button(wrapper).attributes('disabled')).toBeDefined();
  });

  it('explains a blocked call and checks availability again later', async () => {
    mocks.suggest.mockRejectedValue({
      response: { data: { error: 'blocked', reason: 'over_budget' } },
    });
    const wrapper = await mountButton();

    await button(wrapper).trigger('click');
    await flushPromises();
    await mountButton();

    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_REPLY_SUGGESTION.ERRORS.OVER_BUDGET'
    );
    expect(mocks.emit).not.toHaveBeenCalled();
    expect(mocks.getAvailability).toHaveBeenCalledTimes(2);
  });

  it('shows a generic message for provider errors', async () => {
    mocks.suggest.mockRejectedValue({
      response: { data: { error: 'failed', reason: 'timeout' } },
    });
    const wrapper = await mountButton();

    await button(wrapper).trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_REPLY_SUGGESTION.ERRORS.FAILED'
    );
  });

  it('shows the name, or only the icon when compact', async () => {
    const wrapper = await mountButton();
    expect(button(wrapper).attributes('label')).toBe(
      'CRM_REPLY_SUGGESTION.BUTTON'
    );

    await wrapper.setProps({ compact: true });
    expect(button(wrapper).attributes('label') || '').toBe('');
    expect(button(wrapper).attributes('aria-label')).toBe(
      'CRM_REPLY_SUGGESTION.BUTTON'
    );
  });

  it('does nothing when disabled', async () => {
    const wrapper = await mountButton({ disabled: true });

    await button(wrapper).trigger('click');

    expect(mocks.suggest).not.toHaveBeenCalled();
  });
});
