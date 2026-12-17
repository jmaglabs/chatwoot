import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import ConversationExportsAPI from 'dashboard/api/conversationExports';
import ConversationExportsDialog from '../ConversationExportsDialog.vue';

const dialogMethods = vi.hoisted(() => ({ open: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/conversationExports', () => ({
  default: { list: vi.fn(), download: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'confirmButtonLabel', 'cancelButtonLabel'],
    emits: ['confirm', 'close'],
    template:
      '<div><slot /><button data-confirm @click="$emit(\'confirm\')" /></div>',
    methods: dialogMethods,
  },
}));

withFullI18n('en');

const HASH = 'a'.repeat(64);
const completed = {
  id: 12,
  status: 'completed',
  include_private: true,
  since: null,
  until: null,
  messages_count: 34,
  file_size: 204800,
  file_sha256: HASH,
  downloadable: true,
  created_at: 1767261600,
  user: { id: 1, name: 'Agente Teste' },
};
const pending = {
  ...completed,
  id: 13,
  status: 'pending',
  include_private: false,
  since: '2026-01-10T12:00:00Z',
  until: '2026-01-11T12:00:00Z',
  file_sha256: null,
  downloadable: false,
  user: null,
};

const mounted = [];
const renderDialog = async () => {
  const wrapper = mount(ConversationExportsDialog, {
    props: { conversationId: 42 },
  });
  mounted.push(wrapper);
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

describe('Conversation exports history', () => {
  let assign;

  beforeEach(() => {
    vi.clearAllMocks();
    assign = vi.fn();
    vi.stubGlobal('location', { ...window.location, assign });
    ConversationExportsAPI.list.mockResolvedValue({
      data: { payload: [pending, completed] },
    });
    ConversationExportsAPI.download.mockResolvedValue({
      data: { download_url: 'https://files.example.com/x.pdf' },
    });
  });

  afterEach(() => {
    mounted.splice(0).forEach(wrapper => wrapper.unmount());
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it('lists who exported, the options, the status and the file hash', async () => {
    const wrapper = await renderDialog();
    const [first, second] = wrapper.findAll(
      '[data-test-id="conversation-export"]'
    );

    expect(ConversationExportsAPI.list).toHaveBeenCalledWith(42);
    expect(first.text()).toContain('Waiting');
    expect(first.text()).toContain('Requested by removed user');
    expect(first.text()).toContain('Period:');
    expect(first.text()).toContain('Without private notes');
    expect(first.text()).not.toContain('Download');

    expect(second.text()).toContain('Export #12');
    expect(second.text()).toContain('Requested by Agente Teste');
    expect(second.text()).toContain('Ready');
    expect(second.text()).toContain('Whole conversation');
    expect(second.text()).toContain('With private notes');
    expect(second.text()).toContain('34 messages · 200 KB');
    expect(second.text()).toContain(HASH);
  });

  it('downloads through a fresh short-lived link', async () => {
    const wrapper = await renderDialog();
    const button = wrapper
      .findAll('button')
      .find(item => item.text() === 'Download');
    await button.trigger('click');
    await flushPromises();

    expect(ConversationExportsAPI.download).toHaveBeenCalledWith(42, 12);
    expect(assign).toHaveBeenCalledWith('https://files.example.com/x.pdf');
  });

  it('reloads while an export is still being generated', async () => {
    vi.useFakeTimers();
    await renderDialog();
    ConversationExportsAPI.list.mockResolvedValue({
      data: { payload: [{ ...pending, status: 'completed' }, completed] },
    });

    await vi.advanceTimersByTimeAsync(5000);
    expect(ConversationExportsAPI.list).toHaveBeenCalledTimes(2);

    await vi.advanceTimersByTimeAsync(10000);
    expect(ConversationExportsAPI.list).toHaveBeenCalledTimes(2);
  });

  it('refreshes when the server says an export changed', async () => {
    ConversationExportsAPI.list.mockResolvedValue({
      data: { payload: [completed] },
    });
    await renderDialog();

    emitter.emit(BUS_EVENTS.CONVERSATION_EXPORT_UPDATED, { id: 12 });
    await flushPromises();
    expect(ConversationExportsAPI.list).toHaveBeenCalledTimes(2);
  });

  it('shows the reason of a failed export', async () => {
    ConversationExportsAPI.list.mockResolvedValue({
      data: {
        payload: [
          {
            ...pending,
            status: 'failed',
            error_message: 'too_many_messages',
          },
        ],
      },
    });
    const wrapper = await renderDialog();

    expect(wrapper.text()).toContain('Failed');
    expect(wrapper.text()).toContain('Export it by period');
  });

  it('opens a new export from the history', async () => {
    const wrapper = await renderDialog();
    await wrapper.get('[data-confirm]').trigger('click');

    expect(dialogMethods.close).toHaveBeenCalled();
    expect(wrapper.emitted('export')).toHaveLength(1);
  });
});
