import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import CallCaptures from '../CallCaptures.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { downloadBlob } from 'dashboard/helper/downloadHelper';
import ptBR from 'dashboard/i18n/locale/pt_BR/whatsappVoiceCall.json';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
const isAdmin = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));
vi.mock('dashboard/helper/downloadHelper', () => ({ downloadBlob: vi.fn() }));
vi.mock('dashboard/api/whatsappVoiceCalls', () => ({
  default: {
    recording: vi.fn(),
    downloadRecording: vi.fn(),
    transcript: vi.fn(),
  },
}));
vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: { recording: vi.fn(), downloadRecording: vi.fn() },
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
const render = (props, slots = {}) => {
  wrapper = mount(CallCaptures, {
    props: { callId: 9, number: 12, ...props },
    slots,
    attachTo: document.body,
    global: {
      directives: {
        tooltip: (el, { value }) => el.setAttribute('data-tip', value),
      },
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
    denied.clear();
    isAdmin.value = true;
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

  it('says which call each action, audio and text belong to', async () => {
    render({ recording: 'ready', transcript: 'ready' });
    const about = id => {
      const button = byTestId(id);
      expect(button.attributes('data-tip')).toBe(
        button.attributes('aria-label')
      );
      return [button.text(), button.attributes('aria-label')];
    };
    expect(about('call-recording-toggle')).toEqual([
      'Gravação',
      'Ouvir gravação da ligação #12',
    ]);
    expect(about('call-transcript-toggle')).toEqual([
      'Transcrição',
      'Ver transcrição da ligação #12',
    ]);

    await click('call-recording-toggle');
    await click('call-transcript-toggle');
    expect(about('call-recording-toggle')[1]).toBe(
      'Fechar gravação da ligação #12'
    );
    expect(byTestId('call-recording-audio').attributes('aria-label')).toBe(
      'Gravação da ligação #12'
    );
    expect(byTestId('call-transcript').text()).toContain(
      'Transcrição da ligação #12'
    );
  });

  it('does not show the id of the table as the number of the call', () => {
    render({ recording: 'ready', number: null });
    expect(byTestId('call-recording-toggle').attributes('aria-label')).toBe(
      'Ouvir gravação da ligação'
    );
  });

  it('takes the width of the text while closed and opens on demand', async () => {
    const pause = vi
      .spyOn(window.HTMLMediaElement.prototype, 'pause')
      .mockImplementation(() => {});
    render({ recording: 'ready', transcript: 'ready' });
    expect(wrapper.classes()).toContain('w-fit');

    await click('call-recording-toggle');
    expect(wrapper.classes()).toContain('w-full');
    expect(byTestId('call-recording').isVisible()).toBe(true);

    await click('call-recording-toggle');
    expect(pause).toHaveBeenCalled();
    expect(byTestId('call-recording').isVisible()).toBe(false);
    expect(wrapper.classes()).toContain('w-fit');

    await click('call-recording-toggle');
    expect(WhatsappVoiceCallsAPI.recording).toHaveBeenCalledTimes(1);
    pause.mockRestore();
  });

  it('keeps the card of the conversation close to its line when it opens', async () => {
    render({ recording: 'ready' }, { title: 'Ligação #12 · Perdida' });
    expect(wrapper.text()).toContain('Ligação #12 · Perdida');
    await click('call-recording-toggle');
    expect(wrapper.classes()).toContain('w-fit');
    expect(wrapper.classes()).not.toContain('w-full');
  });

  it('downloads nothing until the person asks', () => {
    render({ recording: 'ready', transcript: 'ready' });
    expect(WhatsappVoiceCallsAPI.recording).not.toHaveBeenCalled();
    expect(WhatsappVoiceCallsAPI.transcript).not.toHaveBeenCalled();
    expect(byTestId('call-transcript').isVisible()).toBe(false);
  });

  it('starts with what the person already asked for', async () => {
    render({ recording: 'ready', transcript: 'ready', open: 'transcript' });
    await flushPromises();
    expect(lines()).toHaveLength(3);
    expect(WhatsappVoiceCallsAPI.recording).not.toHaveBeenCalled();
    wrapper.unmount();

    render({ recording: 'ready', transcript: 'ready', open: 'recording' });
    await flushPromises();
    expect(WhatsappVoiceCallsAPI.recording).toHaveBeenCalledWith(9, 0);
    expect(byTestId('call-transcript').isVisible()).toBe(false);
  });

  it('plays the recording from memory and frees it at the end', async () => {
    render({ recording: 'ready' });
    await click('call-recording-toggle');
    const audio = byTestId('call-recording-audio');
    expect(WhatsappVoiceCallsAPI.recording).toHaveBeenCalledWith(9, 0);
    expect(audio.attributes('src')).toBe('blob:call');
    await audio.trigger('loadedmetadata');
    expect(play).toHaveBeenCalled();

    wrapper.unmount();
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:call');
  });

  it('downloads for an administrator, with the number and the day in the name', async () => {
    const file = new Blob(['OggS']);
    WhatsappVoiceCallsAPI.downloadRecording.mockResolvedValue({ data: file });
    render({
      recording: 'ready',
      createdAt: Date.UTC(2026, 11, 28, 15) / 1000,
    });
    await click('call-recording-toggle');
    expect(byTestId('call-recording-download').attributes('aria-label')).toBe(
      'Baixar gravação da ligação #12'
    );

    await click('call-recording-download');
    expect(WhatsappVoiceCallsAPI.downloadRecording).toHaveBeenCalledWith(9, 0);
    expect(downloadBlob.mock.calls).toEqual([
      ['ligacao-12-2026-12-28.ogg', file],
    ]);

    await byTestId('call-recording-audio').trigger('error');
    expect(wrapper.text()).toContain('Este navegador não toca esta gravação.');
    expect(byTestId('call-recording-download').isVisible()).toBe(true);
  });

  it('only plays for who is not an administrator', async () => {
    isAdmin.value = false;
    render({ recording: 'ready' });
    await click('call-recording-toggle');
    const audio = byTestId('call-recording-audio');
    expect(audio.attributes('controlslist')).toBe('nodownload');
    const menu = new MouseEvent('contextmenu', { cancelable: true });
    audio.element.dispatchEvent(menu);
    expect(menu.defaultPrevented).toBe(true);
    await audio.trigger('error');
    expect(byTestId('call-recording-download').exists()).toBe(false);
    expect(wrapper.html()).not.toContain('download=');
  });

  it('leaves the button to the row in the list of calls', async () => {
    render({ recording: 'ready', open: 'recording' });
    await flushPromises();
    expect(byTestId('call-recording-audio').exists()).toBe(true);
    expect(byTestId('call-recording-download').exists()).toBe(false);
  });

  it('brings one audio per agent of a transferred phone call', async () => {
    URL.createObjectURL = vi.fn(({ part }) => `blob:part-${part}`);
    TwilioVoiceCallsAPI.recording.mockImplementation((id, part) =>
      Promise.resolve({ data: { part } })
    );
    render({ source: 'twilio', recording: 'ready', parts: 2 });
    await click('call-recording-toggle');

    expect(TwilioVoiceCallsAPI.recording.mock.calls).toEqual([
      [9, 0],
      [9, 1],
    ]);
    expect(WhatsappVoiceCallsAPI.recording).not.toHaveBeenCalled();
    const audios = wrapper.findAll('audio');
    expect(audios.map(audio => audio.attributes('src'))).toEqual([
      'blob:part-0',
      'blob:part-1',
    ]);
    expect(audios[1].attributes('aria-label')).toContain('2 de 2');

    TwilioVoiceCallsAPI.downloadRecording.mockImplementation((id, part) =>
      Promise.resolve({ data: { part } })
    );
    await click('call-recording-download');
    expect(downloadBlob.mock.calls).toEqual([
      ['ligacao-12-parte-1.mp3', { part: 0 }],
      ['ligacao-12-parte-2.mp3', { part: 1 }],
    ]);
    wrapper.unmount();
    expect(URL.revokeObjectURL).toHaveBeenCalledTimes(2);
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
    expect(byTestId('call-recording-toggle').exists()).toBe(false);
  });

  it('shows nothing without the permission to hear and read them', () => {
    denied.add('call_recording');
    render({ recording: 'ready', transcript: 'failed' });

    expect(wrapper.findAll('button')).toHaveLength(0);
    expect(byTestId('call-transcript-notice').exists()).toBe(false);
  });

  it('says quietly what Meta did not send', () => {
    render({ recording: 'missing', transcript: 'ready' });
    expect(byTestId('call-recording-notice').text()).toBe(
      'Sem gravação: a Meta não enviou o arquivo. Isso pode acontecer em ligações muito curtas.'
    );
    expect(byTestId('call-recording-notice').classes()).toContain(
      'text-n-slate-11'
    );
    expect(byTestId('call-recording-toggle').exists()).toBe(false);
    expect(byTestId('call-transcript-toggle').exists()).toBe(true);
  });

  it('says it once when both are missing', () => {
    render({ recording: 'missing', transcript: 'missing' });
    expect(byTestId('call-both-notice').text()).toContain(
      'Sem gravação nem transcrição'
    );
    expect(byTestId('call-recording-notice').exists()).toBe(false);
    expect(byTestId('call-transcript-notice').exists()).toBe(false);
  });

  it('lets the person try again after an error', async () => {
    WhatsappVoiceCallsAPI.recording.mockRejectedValueOnce(new Error());
    WhatsappVoiceCallsAPI.transcript.mockRejectedValueOnce(new Error());
    render({ recording: 'ready', transcript: 'ready' });
    await click('call-recording-toggle');
    await click('call-transcript-toggle');
    expect(byTestId('call-recording-error').exists()).toBe(true);
    expect(byTestId('call-transcript-error').exists()).toBe(true);

    await click('call-recording-toggle');
    await click('call-transcript-toggle');
    expect(byTestId('call-recording-error').exists()).toBe(false);
    expect(byTestId('call-recording-audio').exists()).toBe(true);
    expect(lines()).toHaveLength(3);
  });
});
