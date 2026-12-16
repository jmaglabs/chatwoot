import { flushPromises, mount } from '@vue/test-utils';
import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import { useAlert } from 'dashboard/composables';
import inboxMgmt from 'dashboard/i18n/locale/en/inboxMgmt.json';
import WahaStatusField from '../WahaStatusField.vue';

const lookup = key =>
  key.split('.').reduce((node, part) => node?.[part], inboxMgmt);

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => String(lookup(key) ?? key) }),
}));

vi.mock('dashboard/api/channel/whatsappChannel', () => ({
  default: {
    getWahaSession: vi.fn(),
    reconnectWahaSession: vi.fn(),
    disconnectWahaSession: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const open = vi.fn();
const close = vi.fn();

const stubs = {
  Button: {
    props: ['label'],
    emits: ['click'],
    template:
      '<button v-bind="$attrs" @click="$emit(\'click\')">{{ label }}</button>',
  },
  Dialog: {
    props: ['title', 'description'],
    emits: ['close'],
    setup(_, { expose }) {
      expose({ open, close });
    },
    template:
      '<div data-test-id="dialog" :data-title="title" :data-description="description"><slot /></div>',
  },
  WahaConnection: {
    name: 'WahaConnection',
    props: { inboxId: Number, phoneNumber: String, autoStart: Boolean },
    emits: ['connected'],
    template: '<div data-test-id="waha-connection" />',
  },
};

const STATES = inboxMgmt.INBOX_MGMT.WAHA.CONNECTION;

const mountField = async session => {
  WhatsappChannelAPI.getWahaSession.mockResolvedValue({ data: session });
  const wrapper = mount(WahaStatusField, {
    props: { inboxId: 3, phoneNumber: '+5521999598465' },
    global: { stubs },
  });
  await flushPromises();
  return wrapper;
};

const stateText = wrapper =>
  wrapper.find('[data-test-id="waha-connection-state"]').text();

describe('WahaStatusField', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it.each([
    ['WORKING', true, STATES.CONNECTED],
    ['STOPPED', false, STATES.DISCONNECTED],
    ['MISSING', false, STATES.DISCONNECTED],
    ['SCAN_QR_CODE', false, STATES.WAITING_QR],
    ['STARTING', false, STATES.WAITING_QR],
    ['FAILED', false, STATES.FAILED],
  ])('shows %s as a simple state', async (status, connected, label) => {
    const wrapper = await mountField({ status, connected });

    expect(stateText(wrapper)).toBe(label);
    expect(wrapper.find('[data-test-id="waha-connect"]').exists()).toBe(
      !connected
    );
    wrapper.unmount();
  });

  it('shows Failed when Chatwoot cannot read the session', async () => {
    WhatsappChannelAPI.getWahaSession.mockRejectedValue(new Error('500'));
    const wrapper = mount(WahaStatusField, {
      props: { inboxId: 3 },
      global: { stubs },
    });
    await flushPromises();

    expect(stateText(wrapper)).toBe(STATES.FAILED);
    wrapper.unmount();
  });

  it('opens the modal with the automatic QR and closes it once connected', async () => {
    const wrapper = await mountField({ status: 'STOPPED', connected: false });
    expect(wrapper.find('[data-test-id="waha-connection"]').exists()).toBe(
      false
    );

    await wrapper.find('[data-test-id="waha-connect"]').trigger('click');

    expect(open).toHaveBeenCalled();
    const dialog = wrapper.find('[data-test-id="dialog"]');
    expect(dialog.attributes('data-description')).toBe(
      STATES.MODAL_INSTRUCTIONS
    );
    const connection = wrapper.findComponent({ name: 'WahaConnection' });
    expect(connection.props()).toEqual({
      inboxId: 3,
      phoneNumber: '+5521999598465',
      autoStart: true,
    });

    connection.vm.$emit('connected', {
      status: 'WORKING',
      connected: true,
      me_name: 'Teste',
    });
    await flushPromises();

    expect(close).toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith(STATES.CONNECTED_ALERT);
    expect(stateText(wrapper)).toBe(STATES.CONNECTED);
    expect(wrapper.find('[data-test-id="waha-connect"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('keeps the WAHA key out of the browser by only calling Chatwoot', async () => {
    const wrapper = await mountField({ status: 'STOPPED', connected: false });

    expect(WhatsappChannelAPI.getWahaSession).toHaveBeenCalledWith(3);
    wrapper.unmount();
  });
});
