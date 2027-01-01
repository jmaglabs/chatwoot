import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmAiVoiceTalkAPI from 'dashboard/api/crmAiVoiceTalk';
import AiTeamVoiceTalk from '../components/AiTeamVoiceTalk.vue';
import { pieces } from '../composables/useReadAloud';
import { plainText } from '../helpers';

withFullI18n('pt_BR');

vi.mock('dashboard/api/crmAiVoiceTalk', () => ({
  default: { getStatus: vi.fn(), transcribe: vi.fn(), speak: vi.fn() },
}));

const options = (extra = {}) => ({
  max_seconds: 60,
  blocked: null,
  price_per_minute_cents: 0.45,
  voices: [
    {
      agent_id: 7,
      agent_name: 'Ana',
      provider: 'elevenlabs',
      price_per_thousand_cents: 5,
    },
  ],
  ...extra,
});

const reply = { id: 2, role: 'assistant', content: '**Foram** 12 conversas.' };

let recorder;
class FakeRecorder {
  constructor() {
    this.state = 'inactive';
    this.mimeType = 'audio/mp4';
    recorder = this;
  }

  start() {
    this.state = 'recording';
  }

  stop() {
    this.state = 'inactive';
    this.ondataavailable?.({ data: new Blob(['fala'], { type: 'audio/mp4' }) });
    this.onstop?.();
  }
}

const stopTrack = vi.fn();
const getUserMedia = vi.fn();
const spoken = [];
const play = vi.fn();
let clock = 0;

const id = name => `[data-testid="${name}"]`;

describe('AiTeamVoiceTalk', () => {
  let send;
  let wrappers = [];

  const mountVoice = async (data = options(), props = {}) => {
    CrmAiVoiceTalkAPI.getStatus.mockResolvedValue({ data });
    const wrapper = mount(AiTeamVoiceTalk, {
      props: { send, ...props },
      attachTo: document.body,
    });
    wrappers.push(wrapper);
    await flushPromises();
    return wrapper;
  };
  const mic = wrapper => wrapper.get(id('ai-voice-mic'));
  const stateOf = wrapper =>
    wrapper.get(id('ai-voice-state')).attributes('data-state');
  // Tap, speak for a second, tap again.
  const say = async wrapper => {
    await mic(wrapper).trigger('click');
    await flushPromises();
    clock += 1000;
    await mic(wrapper).trigger('click');
    await flushPromises();
  };
  const key = async (type, target = window) => {
    const event = new KeyboardEvent(type, {
      code: 'Space',
      bubbles: true,
      cancelable: true,
    });
    target.dispatchEvent(event);
    await flushPromises();
    return event;
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.localStorage.clear();
    spoken.length = 0;
    recorder = null;
    clock = 0;
    vi.spyOn(Date, 'now').mockImplementation(() => clock);
    send = vi.fn().mockResolvedValue(reply);
    getUserMedia.mockResolvedValue({
      getTracks: () => [{ stop: stopTrack }],
    });
    Object.defineProperty(navigator, 'mediaDevices', {
      configurable: true,
      value: { getUserMedia },
    });
    vi.stubGlobal('MediaRecorder', FakeRecorder);
    vi.stubGlobal('SpeechSynthesisUtterance', function Utterance(text) {
      this.text = text;
    });
    vi.stubGlobal('speechSynthesis', {
      getVoices: () => [{ lang: 'pt-BR', localService: true }],
      speak: utterance => spoken.push(utterance),
      cancel: vi.fn(),
    });
    play.mockResolvedValue();
    vi.stubGlobal('Audio', function Player() {
      this.play = play;
      this.pause = vi.fn();
    });
    CrmAiVoiceTalkAPI.transcribe.mockResolvedValue({
      data: { text: 'Como foi a semana?' },
    });
  });

  afterEach(() => {
    wrappers.forEach(wrapper => wrapper.unmount());
    wrappers = [];
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('records, asks the agent and reads the answer with the browser voice', async () => {
    const wrapper = await mountVoice();
    await say(wrapper);

    expect(CrmAiVoiceTalkAPI.transcribe).toHaveBeenCalledTimes(1);
    expect(send).toHaveBeenCalledWith('Como foi a semana?');
    expect(wrapper.get(id('ai-voice-heard')).text()).toContain(
      'Como foi a semana?'
    );
    expect(spoken.at(-1).text).toBe('Foram 12 conversas.');
    expect(stateOf(wrapper)).toBe('speaking');
    expect(CrmAiVoiceTalkAPI.speak).not.toHaveBeenCalled();
    expect(stopTrack).toHaveBeenCalled();

    await wrapper.get(id('ai-voice-stop')).trigger('click');
    expect(stateOf(wrapper)).toBe('idle');
    expect(wrapper.find(id('ai-voice-replay')).exists()).toBe(true);
  });

  it('charges a paid voice only once for the same answer', async () => {
    CrmAiVoiceTalkAPI.speak.mockResolvedValue({
      data: { audio: 'QUJD', content_type: 'audio/mpeg' },
    });
    const wrapper = await mountVoice();
    await wrapper.get(id('ai-voice-select')).setValue('7');
    expect(wrapper.get(id('ai-voice-paid-note')).text()).toContain(
      'ElevenLabs'
    );
    await say(wrapper);
    await wrapper.get(id('ai-voice-stop')).trigger('click');
    await wrapper.get(id('ai-voice-replay')).trigger('click');
    await flushPromises();

    expect(CrmAiVoiceTalkAPI.speak).toHaveBeenCalledTimes(1);
    expect(CrmAiVoiceTalkAPI.speak).toHaveBeenCalledWith(2, 7);
  });

  describe('while the paid voice is being generated', () => {
    const audio = { data: { audio: 'QUJD', content_type: 'audio/mpeg' } };
    let arrive;
    // The silence that unlocks the player is not an answer being played.
    let played;
    const playedAnswers = () =>
      played.filter(src => src.includes('audio/mpeg'));

    beforeEach(() => {
      played = [];
      vi.stubGlobal('Audio', function Player() {
        this.play = () => {
          played.push(this.src);
          return Promise.resolve();
        };
        this.pause = vi.fn();
      });
      CrmAiVoiceTalkAPI.speak.mockReturnValue(
        new Promise(done => {
          arrive = done;
        })
      );
    });

    const waiting = async () => {
      const wrapper = await mountVoice();
      await wrapper.get(id('ai-voice-select')).setValue('7');
      await say(wrapper);
      return wrapper;
    };

    it('does not offer to listen again, and plays it once', async () => {
      const wrapper = await waiting();

      expect(stateOf(wrapper)).toBe('voicing');
      expect(wrapper.find(id('ai-voice-replay')).exists()).toBe(false);

      arrive(audio);
      await flushPromises();

      expect(CrmAiVoiceTalkAPI.speak).toHaveBeenCalledTimes(1);
      expect(playedAnswers()).toHaveLength(1);
      expect(stateOf(wrapper)).toBe('speaking');
    });

    it('does not play it over a new recording', async () => {
      const wrapper = await waiting();
      await mic(wrapper).trigger('click');
      await flushPromises();
      arrive(audio);
      await flushPromises();

      expect(stateOf(wrapper)).toBe('listening');
      expect(playedAnswers()).toHaveLength(0);
      expect(spoken.filter(({ text }) => text.trim())).toHaveLength(0);
    });

    it('does not charge again for an answer still on its way', async () => {
      const wrapper = await waiting();
      await wrapper.get(id('ai-voice-stop')).trigger('click');
      await wrapper.get(id('ai-voice-replay')).trigger('click');
      arrive(audio);
      await flushPromises();

      expect(CrmAiVoiceTalkAPI.speak).toHaveBeenCalledTimes(1);
      expect(playedAnswers()).toHaveLength(1);
    });

    it('does not play the old voice after another one is chosen', async () => {
      const wrapper = await waiting();
      await wrapper.get(id('ai-voice-select')).setValue('');
      arrive(audio);
      await flushPromises();

      expect(playedAnswers()).toHaveLength(0);
      expect(stateOf(wrapper)).toBe('idle');
    });
  });

  it('reads with the browser voice when the paid one fails', async () => {
    CrmAiVoiceTalkAPI.speak.mockRejectedValue(new Error('no credits'));
    const wrapper = await mountVoice();
    await wrapper.get(id('ai-voice-select')).setValue('7');
    await say(wrapper);

    expect(wrapper.get(id('ai-voice-error')).text()).toContain('voz paga');
    expect(spoken.at(-1).text).toBe('Foram 12 conversas.');
  });

  it('sends nothing when the turn is cancelled', async () => {
    const wrapper = await mountVoice();
    await mic(wrapper).trigger('click');
    await flushPromises();
    await wrapper.get(id('ai-voice-cancel')).trigger('click');
    await flushPromises();

    expect(CrmAiVoiceTalkAPI.transcribe).not.toHaveBeenCalled();
    expect(send).not.toHaveBeenCalled();
    expect(stateOf(wrapper)).toBe('idle');
    expect(stopTrack).toHaveBeenCalled();
  });

  it('does not ask the agent when cancelled while the audio is heard', async () => {
    let resolve;
    CrmAiVoiceTalkAPI.transcribe.mockReturnValue(
      new Promise(done => {
        resolve = done;
      })
    );
    const wrapper = await mountVoice();
    await say(wrapper);
    await wrapper.get(id('ai-voice-cancel')).trigger('click');
    resolve({ data: { text: 'Tarde demais' } });
    await flushPromises();

    expect(send).not.toHaveBeenCalled();
  });

  it('ignores an accidental tap', async () => {
    const wrapper = await mountVoice();
    await mic(wrapper).trigger('click');
    await flushPromises();
    await mic(wrapper).trigger('click');
    await flushPromises();

    expect(CrmAiVoiceTalkAPI.transcribe).not.toHaveBeenCalled();
    expect(wrapper.get(id('ai-voice-error')).text()).toContain('Não ouvi nada');
  });

  it('talks while the space bar is held', async () => {
    await mountVoice();
    const down = await key('keydown');
    expect(down.defaultPrevented).toBe(true);
    expect(recorder.state).toBe('recording');
    clock += 1000;
    await key('keyup');

    expect(send).toHaveBeenCalledWith('Como foi a semana?');
  });

  it('leaves the space bar to who is typing', async () => {
    await mountVoice();
    const field = document.createElement('textarea');
    document.body.appendChild(field);
    const down = await key('keydown', field);
    field.remove();

    expect(down.defaultPrevented).toBe(false);
    expect(getUserMedia).not.toHaveBeenCalled();
  });

  it('closes a microphone given after the person let go', async () => {
    let give;
    getUserMedia.mockReturnValue(
      new Promise(done => {
        give = done;
      })
    );
    await mountVoice();
    await key('keydown');
    await key('keyup');
    give({ getTracks: () => [{ stop: stopTrack }] });
    await flushPromises();

    expect(stopTrack).toHaveBeenCalled();
    expect(recorder).toBeNull();
  });

  it('says when the microphone is not available', async () => {
    getUserMedia.mockRejectedValue(new Error('denied'));
    const wrapper = await mountVoice();
    await mic(wrapper).trigger('click');
    await flushPromises();

    expect(wrapper.get(id('ai-voice-error')).text()).toContain('microfone');
  });

  it('shows why it cannot be used, with no microphone', async () => {
    const wrapper = await mountVoice(
      options({ blocked: 'audio_not_accepted' })
    );

    expect(wrapper.get(id('ai-voice-blocked')).text()).toContain(
      'não ouve áudio'
    );
    expect(wrapper.find(id('ai-voice-mic')).exists()).toBe(false);
    await key('keydown');
    expect(getUserMedia).not.toHaveBeenCalled();
  });

  it('shows the reason the audio was refused', async () => {
    CrmAiVoiceTalkAPI.transcribe.mockRejectedValue({
      response: { data: { error_code: 'over_budget' } },
    });
    const wrapper = await mountVoice();
    await say(wrapper);

    expect(wrapper.get(id('ai-voice-error')).text()).toContain(
      'limite de gasto'
    );
    expect(send).not.toHaveBeenCalled();
  });

  it('reads long answers in pieces, without the Markdown marks', () => {
    expect(plainText('## Título\n**Veja** [aqui](https://x.test)')).toBe(
      'Título\nVeja aqui'
    );
    const list = pieces('Uma frase curta. '.repeat(40));
    expect(list.length).toBeGreaterThan(1);
    expect(list.every(piece => piece.length <= 200)).toBe(true);
  });
});
