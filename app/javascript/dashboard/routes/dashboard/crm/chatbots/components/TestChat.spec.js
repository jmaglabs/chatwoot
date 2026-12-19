import { flushPromises, mount } from '@vue/test-utils';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import TestChat from './TestChat.vue';

vi.mock('dashboard/api/crmChatbots', () => ({ default: { test: vi.fn() } }));

const flow = { triggers: [], start: 'menu', blocks: [] };
const waiting = {
  messages: [{ text: 'Pick one', options: ['Sales', 'Support'] }],
  notes: [],
  outcome: { kind: 'waiting', phase: 'asked' },
  block_id: 'menu',
  state: { engine: { block: 'menu' }, memory: {} },
};

const mountChat = () =>
  mount(TestChat, { props: { chatbotId: 7, getFlow: () => flow } });

const texts = (wrapper, kind) =>
  wrapper.findAll(`[data-test="test-${kind}"]`).map(item => item.text());

describe('TestChat', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts the flow on screen and shows the options', async () => {
    CrmChatbotsAPI.test.mockResolvedValue({ data: waiting });
    const wrapper = mountChat();

    await wrapper.get('[data-test="test-start"]').trigger('click');
    await flushPromises();

    expect(CrmChatbotsAPI.test).toHaveBeenCalledWith(7, {
      event: 'start',
      text: null,
      state: null,
      flow,
    });
    expect(texts(wrapper, 'bot')).toEqual(['Pick one']);
    expect(wrapper.findAll('[data-test="test-option"]')).toHaveLength(2);
    expect(wrapper.emitted('block')).toEqual([['menu']]);
  });

  it('answers with an option and shows how it ended', async () => {
    CrmChatbotsAPI.test.mockResolvedValueOnce({ data: waiting });
    CrmChatbotsAPI.test.mockResolvedValueOnce({
      data: {
        messages: [{ text: 'Bye' }],
        notes: ['Label added'],
        outcome: { kind: 'to_human', team: 'Sales' },
        block_id: null,
        state: null,
      },
    });
    const wrapper = mountChat();
    await wrapper.get('[data-test="test-start"]').trigger('click');
    await flushPromises();

    await wrapper.findAll('[data-test="test-option"]')[0].trigger('click');
    await flushPromises();

    expect(CrmChatbotsAPI.test).toHaveBeenLastCalledWith(7, {
      event: 'reply',
      text: 'Sales',
      state: waiting.state,
      flow,
    });
    expect(texts(wrapper, 'customer')).toEqual(['Sales']);
    expect(texts(wrapper, 'note')).toEqual(['Label added']);
    expect(texts(wrapper, 'outcome')).toEqual([
      'CRM_CHATBOTS.TEST.OUTCOMES.to_human_named',
    ]);
    expect(wrapper.find('[data-test="test-input"]').exists()).toBe(false);
  });

  it('skips the time to answer', async () => {
    CrmChatbotsAPI.test.mockResolvedValue({ data: waiting });
    const wrapper = mountChat();
    await wrapper.get('[data-test="test-start"]').trigger('click');
    await flushPromises();

    await wrapper.get('[data-test="test-skip"]').trigger('click');
    await flushPromises();

    expect(CrmChatbotsAPI.test).toHaveBeenLastCalledWith(
      7,
      expect.objectContaining({ event: 'wake', state: waiting.state })
    );
    expect(texts(wrapper, 'note')).toEqual([
      'CRM_CHATBOTS.TEST.SKIPPED_ANSWER',
    ]);
  });

  it('shows the problems of an unfinished flow', async () => {
    const problems = [{ block_id: 'menu', message: 'Write the text.' }];
    CrmChatbotsAPI.test.mockRejectedValue({
      response: { data: { message: 'Write the text.', problems } },
    });
    const wrapper = mountChat();

    await wrapper.get('[data-test="test-start"]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-test="test-error"]').text()).toBe(
      'Write the text.'
    );
    expect(wrapper.emitted('problems')).toEqual([[problems]]);
  });
  it('shows a file by its name, with or without text', async () => {
    CrmChatbotsAPI.test.mockResolvedValue({
      data: {
        messages: [
          { text: 'Our menu', media: { name: 'menu.png', file_type: 'image' } },
          { media: { name: 'price.pdf', file_type: 'file' } },
        ],
        notes: [],
        outcome: { kind: 'completed' },
        block_id: null,
        state: null,
      },
    });
    const wrapper = mountChat();

    await wrapper.get('[data-test="test-start"]').trigger('click');
    await flushPromises();

    expect(texts(wrapper, 'media')).toEqual(['menu.png', 'price.pdf']);
    expect(texts(wrapper, 'bot')).toEqual(['menu.pngOur menu', 'price.pdf']);
  });
});
