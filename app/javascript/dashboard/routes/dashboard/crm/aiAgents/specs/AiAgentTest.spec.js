import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import crmAiAgents from 'dashboard/i18n/locale/en/crmAiAgents.json';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import AiAgentTest from '../components/AiAgentTest.vue';

vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { test: vi.fn(), testMedia: vi.fn() },
}));

const config = { name: 'Luna', instructions: 'Oi' };

const answer = (overrides = {}) => ({
  data: {
    payload: {
      agent_id: 3,
      agent_name: 'Luna',
      reply: 'Olá! Como posso ajudar?',
      handoff: null,
      transfer: null,
      actions: [],
      error: null,
      model: 'gpt-6-luna',
      input_tokens: 120,
      output_tokens: 12,
      cost_cents: 0.02,
      latency_ms: 840,
      ...overrides,
    },
  },
});

const mountTest = (props = {}, global = {}) =>
  mount(AiAgentTest, { props: { agentId: 3, config, ...props }, global });

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const entries = wrapper =>
  wrapper.findAll('[data-testid="ai-agent-test-entry"]');

const say = async (wrapper, text) => {
  await find(wrapper, 'ai-agent-test-text').setValue(text);
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

const reading = (overrides = {}) => ({
  data: {
    payload: {
      agent_id: 3,
      agent_name: 'Luna',
      kind: 'audio',
      text: 'Quero o boleto',
      photo: null,
      handoff: null,
      error: null,
      model: 'gpt-transcribe',
      cost_cents: 0.01,
      latency_ms: 900,
      ...overrides,
    },
  },
});

const audio = new File(['x'], 'audio.ogg', { type: 'audio/ogg' });
const pdf = new File(['x'], 'orcamento.pdf', { type: 'application/pdf' });
const photo = new File(['x'], 'nota.jpg', { type: 'image/jpeg' });
const video = new File(['x'], 'porta.mp4', { type: 'video/mp4' });
const choose = async (wrapper, file) => {
  const input = find(wrapper, 'ai-agent-test-file');
  Object.defineProperty(input.element, 'files', {
    value: [file],
    configurable: true,
  });
  await input.trigger('change');
};
const submit = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

describe('AI agent test', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.test.mockResolvedValue(answer());
    CrmAiAgentsAPI.testMedia.mockResolvedValue(reading());
    URL.createObjectURL = vi.fn(() => 'blob:foto');
    URL.revokeObjectURL = vi.fn();
  });

  it('warns about the credits before anything is asked', () => {
    const wrapper = mountTest();

    expect(wrapper.text()).toContain('CRM_AI_AGENTS.TEST.NOTICE');
    expect(find(wrapper, 'ai-agent-test-draft').exists()).toBe(false);
    expect(CrmAiAgentsAPI.test).not.toHaveBeenCalled();
  });

  it('says it uses the form when that is not published', () => {
    const wrapper = mountTest({ isPublished: false });
    expect(find(wrapper, 'ai-agent-test-draft').exists()).toBe(true);
  });

  it('sends the conversation so far with what is on the form', async () => {
    const wrapper = mountTest();
    await say(wrapper, ' Oi ');
    expect(CrmAiAgentsAPI.test).toHaveBeenCalledWith(3, {
      messages: [{ role: 'user', content: 'Oi' }],
      config,
      answering_id: null,
      transfers: 0,
    });
    expect(entries(wrapper)).toHaveLength(2);
    expect(wrapper.text()).toContain('Olá! Como posso ajudar?');
    expect(find(wrapper, 'ai-agent-test-usage').exists()).toBe(true);
    expect(find(wrapper, 'ai-agent-test-cost').exists()).toBe(true);

    await say(wrapper, 'Quero comprar');
    expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
      { role: 'user', content: 'Oi' },
      { role: 'assistant', content: 'Olá! Como posso ajudar?' },
      { role: 'user', content: 'Quero comprar' },
    ]);
  });

  it.each([
    ['possible_spam', 'Reason: Possible spam.'],
    ['possible_bot', 'Reason: Possible robot.'],
  ])('shows %s going to the team', async (reason, text) => {
    CrmAiAgentsAPI.test.mockResolvedValueOnce(
      answer({
        reply: null,
        handoff: { reason, summary: 'Vende seguidores', message: null },
      })
    );
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages: { en: crmAiAgents },
    });
    const wrapper = mountTest({}, { plugins: [i18n] });
    await say(wrapper, 'Oi');

    const handoff = find(wrapper, 'ai-agent-test-handoff').text();
    expect(handoff).toContain(text);
    expect(handoff).toContain('Vende seguidores');
  });

  it('asks once while the answer is on its way', async () => {
    let finish;
    CrmAiAgentsAPI.test.mockReturnValue(
      new Promise(resolve => {
        finish = resolve;
      })
    );
    const wrapper = mountTest();
    await say(wrapper, 'Oi');
    await say(wrapper, 'Oi de novo');
    expect(CrmAiAgentsAPI.test).toHaveBeenCalledTimes(1);

    finish(answer());
    await flushPromises();
    expect(entries(wrapper)).toHaveLength(2);
  });

  it('goes on with the agent that received the conversation', async () => {
    CrmAiAgentsAPI.test
      .mockResolvedValueOnce(
        answer({
          reply: null,
          transfer: { agent_id: 4, agent_name: 'Sol', summary: 'Boleto' },
        })
      )
      .mockResolvedValueOnce(
        answer({ agent_id: 4, agent_name: 'Sol', reply: 'Aqui é a Sol.' })
      );
    const wrapper = mountTest();
    await say(wrapper, 'Preciso do boleto');

    expect(CrmAiAgentsAPI.test).toHaveBeenCalledTimes(2);
    expect(CrmAiAgentsAPI.test.mock.lastCall[1]).toMatchObject({
      messages: [{ role: 'user', content: 'Preciso do boleto' }],
      answering_id: 4,
      transfers: 1,
    });
    expect(find(wrapper, 'ai-agent-test-transfer').text()).toContain('Boleto');

    await say(wrapper, 'Obrigado');
    expect(CrmAiAgentsAPI.test.mock.lastCall[1].answering_id).toBe(4);
  });

  it('shows the actions it would do and ends at the hand-off', async () => {
    CrmAiAgentsAPI.test.mockResolvedValue(
      answer({
        reply: null,
        handoff: {
          reason: 'customer_asked',
          summary: 'Quer falar com alguém',
          message: 'Um momento.',
        },
        actions: [
          { action: 'move_card', detail: 'Proposta', valid: true },
          { action: 'open_case', detail: null, valid: false },
        ],
      })
    );
    const wrapper = mountTest();
    await say(wrapper, 'Quero uma pessoa');

    const actions = wrapper.findAll('[data-testid="ai-agent-test-action"]');
    expect(actions.map(item => item.text())).toEqual([
      'CRM_AI_AGENTS.TEST.ACTION',
      'CRM_AI_AGENTS.TEST.ACTION_INVALID',
    ]);
    expect(find(wrapper, 'ai-agent-test-handoff').exists()).toBe(true);
    expect(find(wrapper, 'ai-agent-test-over').exists()).toBe(true);
    expect(
      find(wrapper, 'ai-agent-test-text').attributes('disabled')
    ).toBeDefined();

    await find(wrapper, 'ai-agent-test-restart').trigger('click');
    expect(entries(wrapper)).toHaveLength(0);
    expect(find(wrapper, 'ai-agent-test-over').exists()).toBe(false);
  });

  it('gives the message back when the test fails', async () => {
    CrmAiAgentsAPI.test.mockRejectedValue({
      response: { data: { message: 'Muitos testes seguidos.' } },
    });
    const wrapper = mountTest();
    await say(wrapper, 'Oi');

    expect(find(wrapper, 'ai-agent-test-error').text()).toBe(
      'Muitos testes seguidos.'
    );
    expect(entries(wrapper)).toHaveLength(0);
    expect(find(wrapper, 'ai-agent-test-text').element.value).toBe('Oi');
  });

  it('says why the AI gave no answer', async () => {
    CrmAiAgentsAPI.test.mockResolvedValue(
      answer({ reply: null, error: 'empty_reply' })
    );
    const wrapper = mountTest();
    await say(wrapper, 'Oi');
    expect(find(wrapper, 'ai-agent-test-result-error').text()).toBe(
      'CRM_AI_AGENTS.TEST.ERROR_EMPTY'
    );
  });

  describe('audios, photos, PDFs and videos', () => {
    const open = (options = { hear_audio: true, see_images: true }) =>
      mountTest({ config: { ...config, ...options } });

    it('offers only what the agent reads', () => {
      expect(find(open({}), 'ai-agent-test-attach').exists()).toBe(false);

      const offer = options => {
        const wrapper = open(options);
        return [
          find(wrapper, 'ai-agent-test-attach').text(),
          find(wrapper, 'ai-agent-test-file').attributes('accept'),
        ];
      };
      expect(offer({ hear_audio: true })).toEqual([
        'CRM_AI_AGENTS.TEST.ATTACH_AUDIO',
        'audio/*',
      ]);
      expect(offer({ see_images: true })).toEqual([
        'CRM_AI_AGENTS.TEST.ATTACH_PHOTO',
        'image/*',
      ]);
      expect(offer({ hear_audio: true, see_images: true })).toEqual([
        'CRM_AI_AGENTS.TEST.ATTACH_FILE',
        'audio/*,image/*',
      ]);
      expect(offer({ read_pdfs: true })).toEqual([
        'CRM_AI_AGENTS.TEST.ATTACH_PDF',
        'application/pdf,.pdf',
      ]);
      expect(offer({ see_images: true, read_pdfs: true })).toEqual([
        'CRM_AI_AGENTS.TEST.ATTACH_FILE',
        'image/*,application/pdf,.pdf',
      ]);
      expect(offer({ see_videos: true })).toEqual([
        'CRM_AI_AGENTS.TEST.ATTACH_VIDEO',
        'video/*',
      ]);
    });

    it.each([
      ['what is said in it', 'A porta não fecha', 'VIDEO_HEARD'],
      ['that nothing was heard', null, 'VIDEO_NO_WORDS'],
    ])('sends a video with the text and shows %s', async (_, heard, key) => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(
        reading({ kind: 'video', text: heard, video: 'token-3' })
      );
      const wrapper = open({ see_videos: true });
      await choose(wrapper, video);
      expect(URL.createObjectURL).not.toHaveBeenCalled();
      await find(wrapper, 'ai-agent-test-text').setValue('Olha isso');
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
        { role: 'user', content: 'Olha isso', video: 'token-3' },
      ]);
      expect(find(wrapper, 'ai-agent-test-video').text()).toBe('porta.mp4');
      expect(find(wrapper, 'ai-agent-test-heard').text()).toBe(
        `CRM_AI_AGENTS.TEST.${key}`
      );
      expect(find(wrapper, 'ai-agent-test-audio-usage').text()).toBe(
        'CRM_AI_AGENTS.TEST.AUDIO_USAGE'
      );
    });

    it('takes a video file with only sound as an audio', async () => {
      const wrapper = open({ hear_audio: true, see_videos: true });
      await choose(wrapper, video);
      await find(wrapper, 'ai-agent-test-text').setValue('É urgente');
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
        { role: 'user', content: 'Quero o boleto', kind: 'audio' },
        { role: 'user', content: 'É urgente' },
      ]);
      expect(find(wrapper, 'ai-agent-test-video').exists()).toBe(false);
    });

    it('says why a video was not seen', async () => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(
        reading({
          kind: 'video',
          text: null,
          model: null,
          error: 'video_too_long',
          handoff: { reason: 'video_unread', summary: 'Longo', message: null },
        })
      );
      const wrapper = open({ see_videos: true });
      await choose(wrapper, video);
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test).not.toHaveBeenCalled();
      expect(find(wrapper, 'ai-agent-test-result-error').text()).toBe(
        'CRM_AI_AGENTS.TEST.MEDIA_ERRORS.VIDEO_TOO_LONG'
      );
    });

    it('sends an audio as the text heard in it, and only when asked', async () => {
      const wrapper = open();
      await choose(wrapper, audio);
      expect(find(wrapper, 'ai-agent-test-attached').text()).toContain(
        'audio.ogg'
      );
      expect(CrmAiAgentsAPI.testMedia).not.toHaveBeenCalled();

      await find(wrapper, 'ai-agent-test-text').setValue('É urgente');
      await submit(wrapper);
      expect(CrmAiAgentsAPI.testMedia).toHaveBeenCalledWith(3, {
        file: audio,
        config: { ...config, hear_audio: true, see_images: true },
        answeringId: null,
      });
      expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
        { role: 'user', content: 'Quero o boleto', kind: 'audio' },
        { role: 'user', content: 'É urgente' },
      ]);
      expect(find(wrapper, 'ai-agent-test-audio').text()).toBe('audio.ogg');
      expect(find(wrapper, 'ai-agent-test-audio-usage').text()).toBe(
        'CRM_AI_AGENTS.TEST.AUDIO_USAGE'
      );
      expect(find(wrapper, 'ai-agent-test-attached').exists()).toBe(false);
    });

    it('keeps an audio with no speech in the conversation', async () => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(reading({ text: '' }));
      const wrapper = open();
      await choose(wrapper, audio);
      await submit(wrapper);

      expect(wrapper.text()).toContain('CRM_AI_AGENTS.TEST.AUDIO_SILENT');
      expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
        { role: 'user', content: '', kind: 'audio' },
      ]);
    });

    it('sends a photo with the text as its caption', async () => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(
        reading({ kind: 'photo', text: null, photo: 'token-1', model: null })
      );
      const wrapper = open();
      await choose(wrapper, photo);
      await find(wrapper, 'ai-agent-test-text').setValue('Tem este?');
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
        { role: 'user', content: 'Tem este?', photo: 'token-1' },
      ]);
      expect(find(wrapper, 'ai-agent-test-photo').attributes('src')).toBe(
        'blob:foto'
      );
      expect(find(wrapper, 'ai-agent-test-audio-usage').exists()).toBe(false);

      await find(wrapper, 'ai-agent-test-restart').trigger('click');
      expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:foto');
    });

    it.each([
      ['its type', pdf],
      ['its name', new File(['x'], 'ORCAMENTO.PDF', { type: '' })],
    ])('sends a PDF, known by %s, with the text', async (_, file) => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(
        reading({ kind: 'pdf', text: null, pdf: 'token-2', model: null })
      );
      const wrapper = open({ read_pdfs: true });
      await choose(wrapper, file);
      expect(URL.createObjectURL).not.toHaveBeenCalled();
      await find(wrapper, 'ai-agent-test-text').setValue('É este valor?');
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
        { role: 'user', content: 'É este valor?', pdf: 'token-2' },
      ]);
      expect(find(wrapper, 'ai-agent-test-pdf').text()).toBe(file.name);
      expect(find(wrapper, 'ai-agent-test-audio-usage').exists()).toBe(false);
    });

    it('says why a PDF was not read', async () => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(
        reading({
          kind: 'pdf',
          text: null,
          model: null,
          error: 'pdf_password',
          handoff: { reason: 'pdf_unread', summary: 'Senha', message: null },
        })
      );
      const wrapper = open({ read_pdfs: true });
      await choose(wrapper, pdf);
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test).not.toHaveBeenCalled();
      expect(find(wrapper, 'ai-agent-test-result-error').text()).toBe(
        'CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_PASSWORD'
      );
    });

    it('calls a person when the file cannot be read, without asking the AI', async () => {
      CrmAiAgentsAPI.testMedia.mockResolvedValue(
        reading({
          text: null,
          model: null,
          error: 'audio_too_long',
          handoff: { reason: 'audio_unread', summary: 'Longo', message: null },
        })
      );
      const wrapper = open();
      await choose(wrapper, audio);
      await submit(wrapper);

      expect(CrmAiAgentsAPI.test).not.toHaveBeenCalled();
      expect(find(wrapper, 'ai-agent-test-result-error').text()).toBe(
        'CRM_AI_AGENTS.TEST.MEDIA_ERRORS.AUDIO_TOO_LONG'
      );
      expect(find(wrapper, 'ai-agent-test-over').exists()).toBe(true);
    });

    it('gives the file and the text back when the test fails', async () => {
      CrmAiAgentsAPI.testMedia.mockRejectedValue({
        response: { data: { message: 'Envie um áudio ou uma foto.' } },
      });
      const wrapper = open();
      await choose(wrapper, audio);
      await find(wrapper, 'ai-agent-test-text').setValue('É urgente');
      await submit(wrapper);

      expect(find(wrapper, 'ai-agent-test-error').text()).toBe(
        'Envie um áudio ou uma foto.'
      );
      expect(entries(wrapper)).toHaveLength(0);
      expect(find(wrapper, 'ai-agent-test-text').element.value).toBe(
        'É urgente'
      );
      await find(wrapper, 'ai-agent-test-detach').trigger('click');
      expect(find(wrapper, 'ai-agent-test-attached').exists()).toBe(false);
    });
  });
});
