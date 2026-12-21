import { flushPromises, mount } from '@vue/test-utils';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { connectRealtime } from './twilioVoiceAiTest';
import TwilioVoiceAiBrowserTest from './TwilioVoiceAiBrowserTest.vue';

vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: { startAiTest: vi.fn(), finishAiTest: vi.fn() },
}));

vi.mock('./twilioVoiceAiTest', async importOriginal => ({
  ...(await importOriginal()),
  connectRealtime: vi.fn(),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

const session = {
  client_secret: 'ek_fixture',
  max_seconds: 120,
  opening: { instructions: 'Diga: Olá!' },
  farewells: { handoff: 'Transfira.', ended: 'Tchau.' },
  test_token: 'signed-token',
};

const mountTest = () =>
  mount(TwilioVoiceAiBrowserTest, {
    props: { inboxId: 5 },
    global: {
      stubs: {
        NextButton: {
          template: '<button @click="$emit(\'click\')"><slot /></button>',
        },
      },
    },
  });

const microphone = vi.fn();

describe('TwilioVoiceAiBrowserTest', () => {
  let track;

  beforeEach(() => {
    vi.clearAllMocks();
    track = { stop: vi.fn() };
    microphone.mockResolvedValue({ getTracks: () => [track] });
    Object.defineProperty(navigator, 'mediaDevices', {
      value: { getUserMedia: microphone },
      configurable: true,
    });
    TwilioVoiceCallsAPI.finishAiTest.mockResolvedValue({ data: {} });
  });

  it('talks to the AI, shows the transcript and the transfer, and reports the usage once', async () => {
    let handlers;
    const send = vi.fn();
    const close = vi.fn();
    TwilioVoiceCallsAPI.startAiTest.mockResolvedValue({ data: session });
    connectRealtime.mockImplementation(async options => {
      handlers = options;
      return { send, close };
    });
    const wrapper = mountTest();

    await wrapper
      .find('[data-test-id="twilio-voice-ai-test-start"]')
      .trigger('click');
    await flushPromises();

    expect(TwilioVoiceCallsAPI.startAiTest).toHaveBeenCalledWith(5);
    expect(connectRealtime).toHaveBeenCalledWith(
      expect.objectContaining({ clientSecret: 'ek_fixture' })
    );
    handlers.onOpen(send);
    expect(send).toHaveBeenCalledWith({
      type: 'response.create',
      response: session.opening,
    });
    expect(
      wrapper.find('[data-test-id="twilio-voice-ai-test-live"]').exists()
    ).toBe(true);

    handlers.onEvent(
      { type: 'response.output_audio_transcript.done', transcript: 'Olá!' },
      send
    );
    handlers.onEvent(
      {
        type: 'response.function_call_arguments.done',
        call_id: 'c1',
        name: 'transfer_to_human',
        arguments: JSON.stringify({ summary: 'Pedido 12' }),
      },
      send
    );
    handlers.onEvent(
      { type: 'response.done', response: { usage: { output_tokens: 5 } } },
      send
    );
    await wrapper
      .find('[data-test-id="twilio-voice-ai-test-stop"]')
      .trigger('click');
    await flushPromises();

    expect(close).toHaveBeenCalled();
    expect(
      wrapper.find('[data-test-id="twilio-voice-ai-test-transcript"]').text()
    ).toContain('Olá!');
    expect(
      wrapper.find('[data-test-id="twilio-voice-ai-test-result"]').text()
    ).toContain('Pedido 12');
    expect(TwilioVoiceCallsAPI.finishAiTest).toHaveBeenCalledTimes(1);
    expect(TwilioVoiceCallsAPI.finishAiTest).toHaveBeenCalledWith(5, {
      testToken: 'signed-token',
      usage: { responses: [{ output_tokens: 5 }], transcriptions: [] },
    });
    wrapper.unmount();
    expect(TwilioVoiceCallsAPI.finishAiTest).toHaveBeenCalledTimes(1);
  });

  it('says why the test cannot start and frees the microphone', async () => {
    TwilioVoiceCallsAPI.startAiTest.mockRejectedValue({
      response: { data: { error: 'no_key' } },
    });
    const wrapper = mountTest();

    await wrapper
      .find('[data-test-id="twilio-voice-ai-test-start"]')
      .trigger('click');
    await flushPromises();

    expect(
      wrapper.find('[data-test-id="twilio-voice-ai-test-error"]').text()
    ).toBe('TWILIO_VOICE_CALL.AI.TEST.ERRORS.NO_KEY');
    expect(track.stop).toHaveBeenCalled();
    expect(connectRealtime).not.toHaveBeenCalled();
  });

  it('asks for the microphone before anything else', async () => {
    microphone.mockRejectedValue(new Error('denied'));
    const wrapper = mountTest();

    await wrapper
      .find('[data-test-id="twilio-voice-ai-test-start"]')
      .trigger('click');
    await flushPromises();

    expect(
      wrapper.find('[data-test-id="twilio-voice-ai-test-error"]').text()
    ).toBe('TWILIO_VOICE_CALL.AI.TEST.ERRORS.MICROPHONE');
    expect(TwilioVoiceCallsAPI.startAiTest).not.toHaveBeenCalled();
  });
});
