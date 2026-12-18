import { flushPromises, mount } from '@vue/test-utils';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import TwilioTransferPanel from './TwilioTransferPanel.vue';

vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: { transferTargets: vi.fn() },
}));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const agents = [
  { id: 2, name: 'Bia', availability_status: 'online', busy: false },
  { id: 3, name: 'Caio', availability_status: 'online', busy: true },
  { id: 4, name: 'Dani', availability_status: 'offline', busy: false },
];

const mountPanel = async (props = {}) => {
  const wrapper = mount(TwilioTransferPanel, {
    props: { callId: 7, ...props },
    global: { stubs: { Avatar: true } },
  });
  await flushPromises();
  return wrapper;
};

const agentButton = (wrapper, id) =>
  wrapper.find(`[data-test-id="twilio-transfer-agent-${id}"]`);

describe('TwilioTransferPanel', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    TwilioVoiceCallsAPI.transferTargets.mockResolvedValue({
      data: { payload: agents },
    });
  });

  it('only lets the agent choose someone online and free', async () => {
    const wrapper = await mountPanel();
    expect(TwilioVoiceCallsAPI.transferTargets).toHaveBeenCalledWith(7);

    await agentButton(wrapper, 2).trigger('click');
    expect(wrapper.emitted('select')).toEqual([[agents[0]]]);

    expect(agentButton(wrapper, 3).attributes('disabled')).toBeDefined();
    expect(agentButton(wrapper, 3).text()).toContain('TRANSFER.ON_CALL');
    expect(agentButton(wrapper, 4).attributes('disabled')).toBeDefined();
    expect(agentButton(wrapper, 4).text()).toContain('TRANSFER.OFFLINE');
  });

  it('locks the list while a transfer is being sent', async () => {
    const wrapper = await mountPanel({ disabled: true });
    expect(agentButton(wrapper, 2).attributes('disabled')).toBeDefined();
  });

  it('explains an empty list and a failed one', async () => {
    TwilioVoiceCallsAPI.transferTargets.mockResolvedValue({
      data: { payload: [] },
    });
    expect((await mountPanel()).text()).toContain('TRANSFER.EMPTY');

    TwilioVoiceCallsAPI.transferTargets.mockRejectedValue(new Error('500'));
    expect((await mountPanel()).text()).toContain('TRANSFER.LOAD_ERROR');
  });
});
