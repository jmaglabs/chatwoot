import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import ConversationAiAnalysis from '../ConversationAiAnalysis.vue';

withFullI18n('pt_BR');

const modules = vi.hoisted(() => ({ on: true }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccountModules', () => ({
  useAccountModules: () => ({ isModuleOn: () => modules.on }),
}));
vi.mock('dashboard/api/crmConversationAnalyses', () => ({
  default: { show: vi.fn(), analyze: vi.fn() },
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

const mounted = [];
const mountStrip = async (conversationId = 42) => {
  const wrapper = mount(ConversationAiAnalysis, {
    props: { conversationId },
  });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};
const strip = wrapper =>
  wrapper.find('[data-testid="conversation-ai-analysis"]');

beforeEach(() => {
  modules.on = true;
  CrmConversationAnalysesAPI.show.mockResolvedValue({
    data: { analysis: analysis(), can_analyze: false },
  });
});

afterEach(() => {
  mounted.splice(0).forEach(wrapper => wrapper.unmount());
});

describe('ConversationAiAnalysis', () => {
  it('shows the situation and the reason, and the next step when opened', async () => {
    const wrapper = await mountStrip();

    expect(CrmConversationAnalysesAPI.show).toHaveBeenCalledWith(42);
    expect(wrapper.find('[data-testid="ai-analysis-situation"]').text()).toBe(
      'Promessa em aberto'
    );
    expect(wrapper.find('[data-testid="ai-analysis-reason"]').text()).toBe(
      'A equipe prometeu mandar o boleto'
    );
    expect(wrapper.find('[data-testid="ai-analysis-next-step"]').exists()).toBe(
      false
    );

    await wrapper
      .find('[data-testid="conversation-ai-analysis-toggle"]')
      .trigger('click');

    expect(
      wrapper.find('[data-testid="ai-analysis-next-step"]').text()
    ).toContain('Mandar o boleto ao cliente');
    // Only administrators analyse again.
    expect(
      wrapper.find('[data-testid="conversation-ai-analysis-again"]').exists()
    ).toBe(false);
  });

  it('shows nothing before a first analysis', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue({
      data: { analysis: null, can_analyze: true },
    });
    const wrapper = await mountStrip();

    expect(strip(wrapper).exists()).toBe(false);
  });

  it('does not ask the server when the AI module is off', async () => {
    modules.on = false;
    const wrapper = await mountStrip();

    expect(CrmConversationAnalysesAPI.show).not.toHaveBeenCalled();
    expect(strip(wrapper).exists()).toBe(false);
  });

  it('lets administrators analyse again', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue({
      data: { analysis: analysis(), can_analyze: true },
    });
    CrmConversationAnalysesAPI.analyze.mockResolvedValue({
      data: {
        analysis: analysis({ situation: 'resolved', reason: 'Boleto enviado' }),
        can_analyze: true,
      },
    });
    const wrapper = await mountStrip();

    await wrapper
      .find('[data-testid="conversation-ai-analysis-toggle"]')
      .trigger('click');
    await wrapper
      .find('[data-testid="conversation-ai-analysis-again"]')
      .trigger('click');
    await flushPromises();

    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledWith(42);
    expect(wrapper.find('[data-testid="ai-analysis-situation"]').text()).toBe(
      'Resolvida'
    );
    expect(useAlert).toHaveBeenCalledWith('Análise pronta.');
  });

  it('analyses the conversation asked for from the header menu', async () => {
    CrmConversationAnalysesAPI.show.mockResolvedValue({
      data: { analysis: null, can_analyze: true },
    });
    CrmConversationAnalysesAPI.analyze.mockResolvedValue({
      data: { analysis: analysis(), can_analyze: true },
    });
    const wrapper = await mountStrip();

    emitter.emit(BUS_EVENTS.CRM_PENDING_ANALYSIS_REQUESTED, 7);
    await flushPromises();
    expect(CrmConversationAnalysesAPI.analyze).not.toHaveBeenCalled();

    emitter.emit(BUS_EVENTS.CRM_PENDING_ANALYSIS_REQUESTED, 42);
    await wrapper.vm.$nextTick();
    expect(strip(wrapper).text()).toContain('A IA está lendo a conversa…');
    await flushPromises();

    expect(CrmConversationAnalysesAPI.analyze).toHaveBeenCalledWith(42);
    expect(wrapper.find('[data-testid="ai-analysis-next-step"]').exists()).toBe(
      true
    );
  });

  it('keeps the old result and says why when the new analysis fails', async () => {
    CrmConversationAnalysesAPI.analyze.mockResolvedValue({
      data: {
        analysis: analysis({ error_code: 'invalid_answer' }),
        can_analyze: true,
      },
    });
    await mountStrip();

    emitter.emit(BUS_EVENTS.CRM_PENDING_ANALYSIS_REQUESTED, 42);
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'A IA respondeu fora do formato. Tente de novo.'
    );
  });

  it('tells when the AI cannot analyse now', async () => {
    CrmConversationAnalysesAPI.analyze.mockRejectedValue({
      response: { data: { error: 'no_model' } },
    });
    await mountStrip();

    emitter.emit(BUS_EVENTS.CRM_PENDING_ANALYSIS_REQUESTED, 42);
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'Nenhum modelo de IA configurado. Configure em Configurações > IA.'
    );
  });

  it('loads again when another conversation opens', async () => {
    const wrapper = await mountStrip();

    await wrapper.setProps({ conversationId: 43 });
    await flushPromises();

    expect(CrmConversationAnalysesAPI.show).toHaveBeenLastCalledWith(43);
  });
});
