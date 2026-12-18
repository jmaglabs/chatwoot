import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import CallCaptures from '../CallCaptures.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import ptBR from 'dashboard/i18n/locale/pt_BR/whatsappVoiceCall.json';

vi.mock('dashboard/api/whatsappVoiceCalls', () => ({
  default: { recording: vi.fn(), transcript: vi.fn() },
}));

const SEGMENTS = [
  { start: 5.4, speaker: 'agent', text: 'Bom dia' },
  {
    start: 72,
    speaker: 'contact',
    text: '<img src=x onerror="alert(1)"> quero **ajuda**',
  },
  { start: 80, speaker: null, text: 'alô' },
];

let wrapper;
const render = props => {
  wrapper = mount(CallCaptures, {
    props: { callId: 9, ...props },
    attachTo: document.body,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
    },
  });
};
const byTestId = id => wrapper.find(`[data-test-id="${id}"]`);
const lines = () => wrapper.findAll('[data-test-id="call-transcript-line"]');
const click = async id => {
  await byTestId(id).trigger('click');
  await flushPromises();
};

describe('CallCaptures', () => {
  let play;

  beforeEach(() => {
    vi.clearAllMocks();
    URL.createObjectURL = vi.fn(() => 'blob:call');
    URL.revokeObjectURL = vi.fn();
    play = vi
      .spyOn(window.HTMLMediaElement.prototype, 'play')
      .mockResolvedValue();
    WhatsappVoiceCallsAPI.recording.mockResolvedValue({ data: new Blob() });
    WhatsappVoiceCallsAPI.transcript.mockResolvedValue({
      data: { language: 'pt', segments: SEGMENTS },
    });
  });

  afterEach(() => {
    wrapper?.unmount();
    play.mockRestore();
  });

  it('downloads nothing until the person asks', () => {
    render({ recording: 'ready', transcript: 'ready' });
    expect(WhatsappVoiceCallsAPI.recording).not.toHaveBeenCalled();
    expect(WhatsappVoiceCallsAPI.transcript).not.toHaveBeenCalled();
    expect(byTestId('call-transcript').isVisible()).toBe(false);
  });

  it('plays the recording from memory and frees it at the end', async () => {
    render({ recording: 'ready' });
    await click('call-recording-play');
    const audio = byTestId('call-recording-audio');
    expect(WhatsappVoiceCallsAPI.recording).toHaveBeenCalledWith(9);
    expect(audio.attributes('src')).toBe('blob:call');
    await audio.trigger('loadedmetadata');
    expect(play).toHaveBeenCalled();
    expect(byTestId('call-recording-play').exists()).toBe(false);

    wrapper.unmount();
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:call');
  });

  it('offers the file when the browser cannot play it', async () => {
    render({ recording: 'ready' });
    await click('call-recording-play');
    await byTestId('call-recording-audio').trigger('error');
    const link = byTestId('call-recording-download');
    expect(link.attributes('href')).toBe('blob:call');
    expect(link.attributes('download')).toBe('ligacao-9.ogg');
  });

  it('shows who spoke, when and what, always as plain text', async () => {
    render({ transcript: 'ready' });
    await click('call-transcript-toggle');

    expect(lines().map(line => line.text().replace(/\s+/g, ' '))).toEqual([
      '0:05Atendente: Bom dia',
      '1:12Cliente: <img src=x onerror="alert(1)"> quero **ajuda**',
      '1:20 alô',
    ]);
    expect(wrapper.find('img').exists()).toBe(false);
    // Without a recording there is nothing to jump to.
    expect(lines()[0].element.tagName).toBe('DIV');

    await click('call-transcript-toggle');
    expect(byTestId('call-transcript').isVisible()).toBe(false);
    await click('call-transcript-toggle');
    expect(WhatsappVoiceCallsAPI.transcript).toHaveBeenCalledTimes(1);
  });

  it('a line takes the audio to that moment', async () => {
    render({ recording: 'ready', transcript: 'ready' });
    await click('call-transcript-toggle');
    await lines()[1].trigger('click');
    await flushPromises();
    const audio = byTestId('call-recording-audio');
    await audio.trigger('loadedmetadata');
    expect(audio.element.currentTime).toBe(72);
    expect(WhatsappVoiceCallsAPI.recording).toHaveBeenCalledTimes(1);
  });

  it('says when there is no text', async () => {
    WhatsappVoiceCallsAPI.transcript.mockResolvedValue({
      data: { language: null, segments: [] },
    });
    render({ transcript: 'ready' });
    await click('call-transcript-toggle');
    expect(byTestId('call-transcript').text()).toContain('Sem texto');
  });

  it('tells pending from failed', () => {
    render({ recording: 'pending', transcript: 'failed' });
    expect(byTestId('call-recording-notice').text()).toBe(
      'Preparando a gravação…'
    );
    expect(byTestId('call-recording-notice').classes()).toContain(
      'text-n-amber-11'
    );
    expect(byTestId('call-transcript-notice').classes()).toContain(
      'text-n-ruby-11'
    );
    expect(byTestId('call-recording-play').exists()).toBe(false);
  });

  it('lets the person try again after an error', async () => {
    WhatsappVoiceCallsAPI.recording.mockRejectedValueOnce(new Error());
    WhatsappVoiceCallsAPI.transcript.mockRejectedValueOnce(new Error());
    render({ recording: 'ready', transcript: 'ready' });
    await click('call-recording-play');
    await click('call-transcript-toggle');
    expect(byTestId('call-recording-error').exists()).toBe(true);
    expect(byTestId('call-transcript-error').exists()).toBe(true);

    await click('call-recording-play');
    await click('call-transcript-toggle');
    expect(byTestId('call-recording-error').exists()).toBe(false);
    expect(byTestId('call-recording-audio').exists()).toBe(true);
    expect(lines()).toHaveLength(3);
  });
});
