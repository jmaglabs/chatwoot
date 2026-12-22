import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import MessageDetailsAPI from 'dashboard/api/messageDetails';
import MessageDetailsDialog from '../MessageDetailsDialog.vue';

const dialogMethods = vi.hoisted(() => ({ open: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(() => Promise.resolve()),
}));
vi.mock('dashboard/api/messageDetails', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'cancelButtonLabel'],
    emits: ['close'],
    template: '<div><slot /></div>',
    methods: dialogMethods,
  },
}));

withFullI18n('en');

// Fictitious data only.
const failed = {
  id: 501,
  conversation_id: 42,
  source_id: 'wamid.FAKE123',
  message_type: 'outgoing',
  private: false,
  status: 'failed',
  external_error: '131047: Re-engagement message',
  channel: {
    type: 'Channel::Whatsapp',
    provider: 'whatsapp_cloud',
    inbox_id: 3,
    inbox_name: 'Caixa Teste',
  },
  author: { kind: 'ai', name: 'Assistente Teste', via: 'followup' },
  timeline: [
    { key: 'created', at: 1767261600 },
    { key: 'sent_to_platform', at: null },
    { key: 'failed', at: null },
  ],
  edited: false,
  deleted: false,
};

const received = {
  ...failed,
  id: 502,
  source_id: null,
  message_type: 'incoming',
  status: 'received',
  external_error: null,
  author: { kind: 'contact', name: 'Contato Teste', id: 9 },
  timeline: [{ key: 'received', at: 1767261600 }],
  read_by: [
    { id: 7, name: 'Agente Teste A', at: 1767261660 },
    { id: 8, name: 'Agente Teste B', at: 1767261720 },
  ],
};

const mounted = [];
const renderDialog = async () => {
  const wrapper = mount(MessageDetailsDialog, {
    props: { conversationId: 42, messageId: 501 },
    global: { directives: { tooltip: {} } },
  });
  mounted.push(wrapper);
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('MessageDetailsDialog', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    MessageDetailsAPI.get.mockResolvedValue({ data: failed });
  });

  afterEach(() => {
    mounted.splice(0).forEach(wrapper => wrapper.unmount());
  });

  it('opens the dialog and loads the message details', async () => {
    await renderDialog();

    expect(dialogMethods.open).toHaveBeenCalled();
    expect(MessageDetailsAPI.get).toHaveBeenCalledWith(42, 501);
  });

  it('shows the status, the failure reason, the ids and the origin', async () => {
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-status').text()).toBe('Failed');
    expect(byTestId(wrapper, 'message-details-error').text()).toContain(
      '131047: Re-engagement message'
    );
    expect(byTestId(wrapper, 'message-details-id').text()).toBe('501');
    expect(byTestId(wrapper, 'message-details-source-id').text()).toBe(
      'wamid.FAKE123'
    );
    expect(wrapper.text()).toContain('WhatsApp (official API)');
    expect(wrapper.text()).toContain('Caixa Teste');
    expect(byTestId(wrapper, 'message-details-author').text()).toBe(
      'AI agent · Assistente Teste'
    );
    expect(wrapper.text()).toContain('CRM follow-up');
  });

  it('names a phone call inbox (Twilio) by its channel', async () => {
    MessageDetailsAPI.get.mockResolvedValue({
      data: {
        ...failed,
        channel: { type: 'Channel::TwilioVoice', inbox_id: 4 },
      },
    });
    const wrapper = await renderDialog();

    expect(wrapper.text()).toContain('Calls (Twilio)');
    expect(wrapper.text()).not.toContain('TwilioVoice');
  });

  it('marks steps without a saved time as not recorded', async () => {
    const wrapper = await renderDialog();
    const steps = byTestId(wrapper, 'message-details-timeline').findAll('li');

    expect(steps).toHaveLength(3);
    expect(steps[0].text()).not.toContain('Not recorded');
    expect(steps[1].text()).toContain('Not recorded');
    expect(steps[2].text()).toContain('Not recorded');
  });

  it('hides the platform id, error and via when there is no data', async () => {
    MessageDetailsAPI.get.mockResolvedValue({ data: received });
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-status').text()).toBe(
      'Received from the customer'
    );
    expect(byTestId(wrapper, 'message-details-error').exists()).toBe(false);
    expect(byTestId(wrapper, 'message-details-source-id').exists()).toBe(false);
    expect(byTestId(wrapper, 'copy-source-id').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Sent through');
  });

  it('lists the teammates who read the message', async () => {
    MessageDetailsAPI.get.mockResolvedValue({ data: received });
    const wrapper = await renderDialog();
    const section = byTestId(wrapper, 'message-details-read-by');
    const readers = section.findAll('li');

    expect(section.text()).toContain('Read by teammates');
    expect(readers).toHaveLength(2);
    expect(readers[0].text()).toContain('Agente Teste A');
    expect(readers[1].text()).toContain('Agente Teste B');
    expect(section.text()).not.toContain('Not recorded');
  });

  it('shows not recorded when no teammate read is saved', async () => {
    MessageDetailsAPI.get.mockResolvedValue({
      data: { ...received, read_by: [] },
    });
    const wrapper = await renderDialog();
    const section = byTestId(wrapper, 'message-details-read-by');

    expect(section.findAll('li')).toHaveLength(0);
    expect(section.text()).toContain('Not recorded');
  });

  it('hides the read section when the server does not send it', async () => {
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-read-by').exists()).toBe(false);
  });

  it('copies the ids', async () => {
    const wrapper = await renderDialog();

    await byTestId(wrapper, 'copy-source-id').trigger('click');
    await flushPromises();

    expect(copyTextToClipboard).toHaveBeenCalledWith('wamid.FAKE123');
    expect(useAlert).toHaveBeenCalledWith('Copied to the clipboard');
  });

  it('shows an error when the details cannot be loaded', async () => {
    MessageDetailsAPI.get.mockRejectedValue(new Error('403'));
    const wrapper = await renderDialog();

    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    expect(byTestId(wrapper, 'message-details').exists()).toBe(false);
  });
});
