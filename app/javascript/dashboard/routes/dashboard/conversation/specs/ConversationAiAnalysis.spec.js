import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import {
  requestAnalysis,
  takeAnalysisRequest,
} from 'dashboard/routes/dashboard/crm/attendance/analysisRequest';
import ConversationAiAnalysis from '../ConversationAiAnalysis.vue';

withFullI18n('pt_BR');

const mocks = vi.hoisted(() => ({ chat: null }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await vi.importActual('vue');
  mocks.chat = ref({});
  return { useMapGetter: () => mocks.chat };
});
vi.mock('dashboard/api/crmConversationAnalyses', () => ({
  default: { show: vi.fn(), analyze: vi.fn(), settle: vi.fn() },
}));

const analysis = (overrides = {}) => ({
  situation: 'team_promise',
  reason: 'A equipe prometeu mandar o boleto',
  next_step: 'Mandar o boleto ao cliente',
  analyzed_at: '2026-12-24T10:00:00Z',
  error_code: null,
  changed_since: false,
  queued: false,
  ...overrides,
});
const answer = (result, canAnalyze = true) => ({
  data: { analysis: result, can_analyze: canAnalyze },
});

const mounted = [];
const mountBlock = async (conversationId = 42) => {
  const wrapper = mount(ConversationAiAnalysis, { props: { conversationId } });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};
const pendingAnswer = () => {
  const pending = {};
  CrmConversationAnalysesAPI.analyze.mockReturnValueOnce(
    new Promise((resolve, reject) => {
      Object.assign(pending, { resolve, reject });
    })
  );
  return pending;
};
const READING = 'A IA está lendo a conversa…';
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const run = wrapper => find(wrapper, 'conversation-ai-analysis-run');

beforeEach(() => {
  vi.clearAllMocks();
  mocks.chat.value = {};
  CrmConversationAnalysesAPI.show.mockResolvedValue(answer(analysis(), false));
  CrmConversationAnalysesAPI.analyze.mockResolvedValue(answer(analysis()));
});

afterEach(() => {
  mounted.splice(0).forEach(wrapper => wrapper.unmount());
  takeAnalysisRequest(0);
  vi.useRealTimers();
});

describe('ConversationAiAnalysis', () => {
  it('shows the situation, the reason and the next step', async () => {
    const wrapper = await mountBlock();

    expect(CrmConversationAnalysesAPI.show).toHaveBeenCalledWith(42);
    expect(find(wrapper, 'ai-analysis-situation').text()).toBe(
      'Promessa em aberto'
    );
    expect(find(wrapper, 'ai-analysis-reason').text()).toBe(
      'A equipe prometeu mandar o boleto'
    );
    expect(find(wrapper, 'ai-analysis-next-step').text()).toContain(
      'Mandar o boleto ao cliente'
    );
    // Only administrators run it.
    expect(run(wrapper).exists()).toBe(false);
  });

  it('before a first analysis, only administrators see it, with the button', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(null, false));
    const attendant = await mountBlock();
    expect(find(attendant, 'conversation-ai-analysis').exists()).toBe(false);

    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(null));
    const admin = await mountBlock();
    expect(run(admin).text()).toBe('Analisar com IA');
    expect(CrmConversationAnalysesAPI.analyze).not.toHaveBeenCalled();
  });

  it('lets administrators analyse again', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(analysis()));
    const pending = pendingAnswer();
    const wrapper = await mountBlock();

    expect(run(wrapper).text()).toBe('Analisar de novo');
    await run(wrapper).trigger('click');
    expect(wrapper.text()).toContain(READING);
    pending.resolve(
      answer(analysis({ situation: 'resolved', reason: 'Boleto enviado' }))
    );
    await flushPromises();

    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledWith(42);
    expect(find(wrapper, 'ai-analysis-situation').text()).toBe('Resolvida');
    expect(useAlert).toHaveBeenCalledWith('Análise pronta.');
  });

  it('runs what the header menu asked for, also before the panel opened, once', async () => {
    requestAnalysis(42);
    const wrapper = await mountBlock();
    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledTimes(1);

    requestAnalysis(42);
    await flushPromises();
    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledTimes(2);

    await wrapper.setProps({ conversationId: 43 });
    await wrapper.setProps({ conversationId: 42 });
    await flushPromises();
    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledTimes(2);
  });

  it('never runs a request of another conversation or an old one', async () => {
    requestAnalysis(7);
    await mountBlock();
    await mountBlock(7);
    expect(CrmConversationAnalysesAPI.analyze).not.toHaveBeenCalled();

    vi.useFakeTimers({ toFake: ['Date'] });
    requestAnalysis(99);
    vi.setSystemTime(Date.now() + 60000);
    await mountBlock(99);
    expect(CrmConversationAnalysesAPI.analyze).not.toHaveBeenCalled();
  });

  it('keeps the new result when the first load answers later', async () => {
    let answerLoad;
    CrmConversationAnalysesAPI.show.mockReturnValue(
      new Promise(resolve => {
        answerLoad = resolve;
      })
    );
    CrmConversationAnalysesAPI.analyze.mockResolvedValue(
      answer(analysis({ situation: 'resolved' }))
    );
    requestAnalysis(42);
    const wrapper = await mountBlock();
    answerLoad(answer(analysis()));
    await flushPromises();

    expect(find(wrapper, 'ai-analysis-situation').text()).toBe('Resolvida');
  });

  it('does not say it is reading a conversation opened meanwhile', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(null));
    const first = pendingAnswer();
    const wrapper = await mountBlock();
    await run(wrapper).trigger('click');
    await wrapper.setProps({ conversationId: 43 });
    await flushPromises();

    expect(CrmConversationAnalysesAPI.show).toHaveBeenLastCalledWith(43);
    expect(wrapper.text()).not.toContain(READING);

    // That one can be read at the same time, and the first does not show here.
    const second = pendingAnswer();
    await run(wrapper).trigger('click');
    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenLastCalledWith(43);
    first.resolve(answer(analysis({ situation: 'resolved' })));
    await flushPromises();
    expect(wrapper.text()).toContain(READING);
    expect(find(wrapper, 'ai-analysis-situation').exists()).toBe(false);
    second.resolve(answer(analysis()));
    await flushPromises();
    expect(find(wrapper, 'ai-analysis-situation').text()).toBe(
      'Promessa em aberto'
    );
  });

  it('closed and opened again, it still reads, once, and shows the result', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(analysis()));
    const pending = pendingAnswer();
    const closed = await mountBlock();
    await run(closed).trigger('click');
    closed.unmount();

    const wrapper = await mountBlock();
    expect(wrapper.text()).toContain(READING);
    expect(run(wrapper).exists()).toBe(false);
    requestAnalysis(42);
    await flushPromises();
    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledTimes(1);

    pending.resolve(answer(analysis({ situation: 'resolved' })));
    await flushPromises();
    expect(find(wrapper, 'ai-analysis-situation').text()).toBe('Resolvida');
    expect(wrapper.text()).not.toContain(READING);
    expect(run(wrapper).exists()).toBe(true);
    expect(useAlert).toHaveBeenCalledTimes(1);
  });

  it('opened again, it keeps the result before when the reading fails', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(analysis()));
    const pending = pendingAnswer();
    const closed = await mountBlock();
    await run(closed).trigger('click');
    closed.unmount();
    const wrapper = await mountBlock();
    pending.reject({ response: { data: { error: 'already_reading' } } });
    await flushPromises();

    expect(find(wrapper, 'ai-analysis-situation').text()).toBe(
      'Promessa em aberto'
    );
    expect(run(wrapper).exists()).toBe(true);
    expect(useAlert).toHaveBeenCalledTimes(1);
    expect(useAlert).toHaveBeenCalledWith(
      'A IA já está lendo esta conversa. Abra de novo em instantes para ver o resultado.'
    );
  });

  it('says why when the new analysis fails', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(analysis()));
    CrmConversationAnalysesAPI.analyze.mockResolvedValue(
      answer(analysis({ error_code: 'invalid_answer' }))
    );
    const wrapper = await mountBlock();
    await run(wrapper).trigger('click');
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith(
      'A IA respondeu fora do formato. Tente de novo.'
    );

    CrmConversationAnalysesAPI.analyze.mockRejectedValue({
      response: { data: { error: 'no_model' } },
    });
    await run(wrapper).trigger('click');
    await flushPromises();
    expect(useAlert).toHaveBeenLastCalledWith(
      'Nenhum modelo de IA configurado. Configure em Configurações > IA.'
    );
  });

  it('with the attendance going on, says when the AI checks it, and reads it again once it ends', async () => {
    mocks.chat.value = { id: 42, status: 'open' };
    CrmConversationAnalysesAPI.show.mockResolvedValue({
      data: { analysis: null, can_analyze: false, after_close: true },
    });
    const wrapper = await mountBlock();
    expect(
      find(wrapper, 'conversation-ai-analysis-after-close').text()
    ).not.toBe('');
    expect(run(wrapper).exists()).toBe(false);

    CrmConversationAnalysesAPI.show.mockResolvedValue(answer(analysis()));
    mocks.chat.value = { id: 42, status: 'resolved' };
    await flushPromises();
    expect(CrmConversationAnalysesAPI.show).toHaveBeenCalledTimes(2);
    expect(find(wrapper, 'conversation-ai-analysis-after-close').exists()).toBe(
      false
    );
    expect(find(wrapper, 'ai-analysis-situation').text()).toBe(
      'Promessa em aberto'
    );
  });

  it('marks it as done and takes it back, only for who may do it', async () => {
    const settle = wrapper => find(wrapper, 'conversation-ai-analysis-settle');
    expect(settle(await mountBlock()).exists()).toBe(false);

    const data = result => ({ data: { analysis: result, can_settle: true } });
    CrmConversationAnalysesAPI.show.mockResolvedValue(data(analysis()));
    CrmConversationAnalysesAPI.settle.mockResolvedValue(
      data(analysis({ settled: true }))
    );
    const wrapper = await mountBlock();
    expect(settle(wrapper).text()).toBe('Marcar como feito');
    await settle(wrapper).trigger('click');
    await flushPromises();
    expect(CrmConversationAnalysesAPI.settle).toHaveBeenLastCalledWith(
      42,
      true
    );
    expect(wrapper.text()).toContain('Marcada como feita');

    CrmConversationAnalysesAPI.settle.mockResolvedValue(data(analysis()));
    await settle(wrapper).trigger('click');
    await flushPromises();
    expect(CrmConversationAnalysesAPI.settle).toHaveBeenLastCalledWith(
      42,
      false
    );
    expect(wrapper.text()).not.toContain('Marcada como feita');
  });

  it('has nothing to mark as done when nothing is left to do', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue({
      data: { analysis: analysis({ situation: 'resolved' }), can_settle: true },
    });
    const wrapper = await mountBlock();
    expect(find(wrapper, 'conversation-ai-analysis-settle').exists()).toBe(
      false
    );
  });
});
