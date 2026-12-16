import { flushPromises, mount } from '@vue/test-utils';
import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import { useAlert } from 'dashboard/composables';
import inboxMgmt from 'dashboard/i18n/locale/en/inboxMgmt.json';
import WahaConnection from '../WahaConnection.vue';

const lookup = key =>
  key.split('.').reduce((node, part) => node?.[part], inboxMgmt);

// Resolve against the real English copy so a missing or renamed key fails the test.
const translate = (key, named = {}) =>
  String(lookup(key) ?? key).replace(
    /\{(\w+)\}/g,
    (match, name) => named[name] ?? match
  );

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (key, named) => translate(key, named) }),
}));

vi.mock('dashboard/api/channel/whatsappChannel', () => ({
  default: {
    getWahaSession: vi.fn(),
    reconnectWahaSession: vi.fn(),
    disconnectWahaSession: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const stubs = {
  Banner: {
    props: ['color'],
    template: '<div data-test-id="banner" :data-color="color"><slot /></div>',
  },
  Button: {
    props: ['label'],
    emits: ['click'],
    template:
      '<button v-bind="$attrs" @click="$emit(\'click\')">{{ label }}</button>',
  },
  ConfirmButton: {
    props: ['label'],
    emits: ['click'],
    template:
      '<button v-bind="$attrs" @click="$emit(\'click\')">{{ label }}</button>',
  },
};

const mountConnection = async (session, extraProps = {}) => {
  WhatsappChannelAPI.getWahaSession.mockResolvedValue({ data: session });
  const wrapper = mount(WahaConnection, {
    props: { inboxId: 7, phoneNumber: '+5511988887777', ...extraProps },
    global: { stubs },
  });
  await flushPromises();
  return wrapper;
};

describe('WahaConnection', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('shows the QR code while WAHA waits for a scan', async () => {
    const wrapper = await mountConnection({
      status: 'SCAN_QR_CODE',
      connected: false,
      qr_code: 'data:image/png;base64,UVI=',
    });

    expect(WhatsappChannelAPI.getWahaSession).toHaveBeenCalledWith(7);
    expect(wrapper.find('[data-test-id="waha-status"]').text()).toBe(
      inboxMgmt.INBOX_MGMT.WAHA.STATUS.SCAN_QR_CODE
    );
    expect(wrapper.find('[data-test-id="waha-qr"]').attributes('src')).toBe(
      'data:image/png;base64,UVI='
    );
    expect(wrapper.find('[data-test-id="waha-reconnect"]').exists()).toBe(true);
    expect(wrapper.find('[data-test-id="waha-disconnect"]').exists()).toBe(
      false
    );
    wrapper.unmount();
  });

  it('shows the linked account, warns about another number and emits connected', async () => {
    const wrapper = await mountConnection({
      status: 'WORKING',
      connected: true,
      me_name: 'Loja Teste',
      me_phone: '+5521977776666',
      phone_mismatch: true,
    });

    expect(wrapper.text()).toContain('Loja Teste · +5521977776666');
    const banner = wrapper.find('[data-test-id="banner"]');
    expect(banner.attributes('data-color')).toBe('amber');
    expect(banner.text()).toContain('+5521977776666');
    expect(banner.text()).toContain('+5511988887777');
    expect(wrapper.find('[data-test-id="waha-qr"]').exists()).toBe(false);
    expect(wrapper.find('[data-test-id="waha-disconnect"]').exists()).toBe(
      true
    );
    expect(wrapper.emitted('connected')).toHaveLength(1);
    wrapper.unmount();
  });

  it('asks WAHA for a new QR code', async () => {
    const wrapper = await mountConnection({
      status: 'FAILED',
      connected: false,
    });
    WhatsappChannelAPI.reconnectWahaSession.mockResolvedValue({
      data: { status: 'STARTING', connected: false },
    });

    await wrapper.find('[data-test-id="waha-reconnect"]').trigger('click');
    await flushPromises();

    expect(WhatsappChannelAPI.reconnectWahaSession).toHaveBeenCalledWith(7);
    expect(useAlert).toHaveBeenCalledWith(
      inboxMgmt.INBOX_MGMT.WAHA.RECONNECT_SUCCESS
    );
    expect(wrapper.find('[data-test-id="waha-status"]').text()).toBe(
      inboxMgmt.INBOX_MGMT.WAHA.STATUS.STARTING
    );
    wrapper.unmount();
  });

  it('shows the server error when the session cannot be loaded', async () => {
    WhatsappChannelAPI.getWahaSession.mockRejectedValue({
      response: { data: { message: 'WAHA returned HTTP 500' } },
    });
    const wrapper = mount(WahaConnection, {
      props: { inboxId: 7 },
      global: { stubs },
    });
    await flushPromises();

    const banner = wrapper.find('[data-test-id="banner"]');
    expect(banner.attributes('data-color')).toBe('ruby');
    expect(banner.text()).toBe('WAHA returned HTTP 500');
    wrapper.unmount();
  });
});

describe('WahaConnection with autoStart', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('starts a stopped session and shows the QR code without a click', async () => {
    const waiting = {
      status: 'SCAN_QR_CODE',
      connected: false,
      qr_code: 'data:image/png;base64,QTE=',
    };
    WhatsappChannelAPI.reconnectWahaSession.mockResolvedValue({
      data: waiting,
    });
    WhatsappChannelAPI.getWahaSession
      .mockResolvedValueOnce({ data: { status: 'STOPPED', connected: false } })
      .mockResolvedValue({ data: waiting });
    const wrapper = mount(WahaConnection, {
      props: { inboxId: 7, autoStart: true },
      global: { stubs },
    });
    await flushPromises();

    expect(WhatsappChannelAPI.reconnectWahaSession).toHaveBeenCalledTimes(1);
    expect(useAlert).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test-id="waha-qr"]').attributes('src')).toBe(
      'data:image/png;base64,QTE='
    );
    expect(wrapper.find('[data-test-id="waha-qr-countdown"]').text()).toBe(
      'This code expires in 30 s. A new one appears automatically.'
    );
    wrapper.unmount();
  });

  it('does not restart a session that already shows a QR code', async () => {
    const wrapper = await mountConnection(
      {
        status: 'SCAN_QR_CODE',
        connected: false,
        qr_code: 'data:image/png;base64,UVI=',
      },
      { autoStart: true }
    );

    expect(WhatsappChannelAPI.reconnectWahaSession).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('counts down and renews the QR code when it expires', async () => {
    const wrapper = await mountConnection(
      {
        status: 'SCAN_QR_CODE',
        connected: false,
        qr_code: 'data:image/png;base64,UVI=',
      },
      { autoStart: true }
    );
    WhatsappChannelAPI.reconnectWahaSession.mockResolvedValue({
      data: {
        status: 'SCAN_QR_CODE',
        connected: false,
        qr_code: 'data:image/png;base64,TkVX',
      },
    });

    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.find('[data-test-id="waha-qr-countdown"]').text()).toBe(
      'This code expires in 20 s. A new one appears automatically.'
    );

    await vi.advanceTimersByTimeAsync(21000);
    await flushPromises();

    expect(WhatsappChannelAPI.reconnectWahaSession).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-test-id="waha-qr"]').attributes('src')).toBe(
      'data:image/png;base64,TkVX'
    );
    wrapper.unmount();
  });

  it('stops renewing after a few attempts and leaves the button', async () => {
    WhatsappChannelAPI.reconnectWahaSession.mockResolvedValue({
      data: { status: 'FAILED', connected: false },
    });
    const wrapper = await mountConnection(
      { status: 'FAILED', connected: false },
      { autoStart: true }
    );
    WhatsappChannelAPI.getWahaSession.mockResolvedValue({
      data: { status: 'FAILED', connected: false },
    });

    await vi.advanceTimersByTimeAsync(60000);
    await flushPromises();

    expect(WhatsappChannelAPI.reconnectWahaSession).toHaveBeenCalledTimes(5);
    expect(wrapper.text()).toContain(inboxMgmt.INBOX_MGMT.WAHA.QR_EXPIRED);
    expect(wrapper.find('[data-test-id="waha-reconnect"]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('emits connected when the phone reads the code', async () => {
    const wrapper = await mountConnection(
      {
        status: 'SCAN_QR_CODE',
        connected: false,
        qr_code: 'data:image/png;base64,UVI=',
      },
      { autoStart: true }
    );
    WhatsappChannelAPI.getWahaSession.mockResolvedValue({
      data: { status: 'WORKING', connected: true, me_name: 'Loja' },
    });

    await vi.advanceTimersByTimeAsync(3500);
    await flushPromises();

    expect(wrapper.emitted('connected')).toHaveLength(1);
    expect(wrapper.find('[data-test-id="waha-qr"]').exists()).toBe(false);
    wrapper.unmount();
  });
});
