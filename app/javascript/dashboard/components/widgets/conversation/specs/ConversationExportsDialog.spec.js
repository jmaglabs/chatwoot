import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useAlert } from 'dashboard/composables';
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
  expires_at: 1769853600,
  user: { id: 1, name: 'Agente Teste' },
};
const pending = {
  ...completed,
  id: 13,
  status: 'pending',
  include_private: false,
  since: '2026-01-10T12:00:00Z',
  until: '2026-01-11T12:00:00Z',
  messages_count: null,
  file_size: null,
  file_sha256: null,
  downloadable: false,
  expires_at: null,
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

const openButton = wrapper =>
  wrapper.findAll('button').find(item => item.text() === 'Open PDF');

describe('Conversation exports history', () => {
  let tab;

  beforeEach(() => {
    vi.clearAllMocks();
    tab = { closed: false, close: vi.fn(), location: { href: '' } };
    vi.spyOn(window, 'open').mockReturnValue(tab);
    URL.createObjectURL = vi.fn(() => 'blob:pdf-1');
    URL.revokeObjectURL = vi.fn();
    ConversationExportsAPI.list.mockResolvedValue({
      data: { payload: [pending, completed] },
    });
    ConversationExportsAPI.download.mockResolvedValue({
      data: new Blob(['%PDF-1.4'], { type: 'application/pdf' }),
    });
  });

  afterEach(() => {
    mounted.splice(0).forEach(wrapper => wrapper.unmount());
    vi.restoreAllMocks();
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
    expect(first.text()).not.toContain('Open PDF');
    expect(first.text()).not.toContain('messages ·');

    expect(second.text()).toContain('Export #12');
    expect(second.text()).toContain('Requested by Agente Teste');
    expect(second.text()).toContain('Ready');
    expect(second.text()).toContain('Whole conversation');
    expect(second.text()).toContain('With private notes');
    expect(second.text()).toContain('34 messages · 200 KB');
    expect(second.text()).toContain(HASH);
    expect(second.text()).toContain('Available until');
  });

  it('opens the PDF from the authenticated route in a new tab', async () => {
    const wrapper = await renderDialog();
    await openButton(wrapper).trigger('click');
    await flushPromises();

    expect(window.open).toHaveBeenCalledWith('', '_blank');
    expect(ConversationExportsAPI.download).toHaveBeenCalledWith(42, 12);
    expect(tab.location.href).toBe('blob:pdf-1');
  });

  it('tells the user when the PDF has expired', async () => {
    ConversationExportsAPI.download.mockRejectedValue({
      response: { status: 410 },
    });
    const wrapper = await renderDialog();
    await openButton(wrapper).trigger('click');
    await flushPromises();

    expect(tab.close).toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith(
      'This PDF has expired and was deleted. Create a new export if you need it.'
    );
    expect(ConversationExportsAPI.list).toHaveBeenCalledTimes(2);
  });

  it('shows an expired export without the open button', async () => {
    ConversationExportsAPI.list.mockResolvedValue({
      data: {
        payload: [{ ...completed, status: 'expired', downloadable: false }],
      },
    });
    const wrapper = await renderDialog();

    expect(wrapper.text()).toContain('Expired');
    expect(wrapper.text()).toContain('This PDF has expired');
    expect(openButton(wrapper)).toBeUndefined();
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
