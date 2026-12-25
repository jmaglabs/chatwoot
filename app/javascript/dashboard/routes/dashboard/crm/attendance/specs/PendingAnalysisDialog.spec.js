import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import PendingAnalysisDialog from '../PendingAnalysisDialog.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/crmConversationAnalyses', () => ({
  default: {
    choices: vi.fn(),
    estimate: vi.fn(),
    analyzeMany: vi.fn(),
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'confirmButtonLabel', 'disableConfirmButton'],
    emits: ['confirm', 'close'],
    data: () => ({ shown: false }),
    methods: {
      open() {
        this.shown = true;
      },
      close() {
        this.shown = false;
      },
    },
    template:
      '<section v-if="shown" data-testid="dialog"><h2>{{ title }}</h2><slot /><button data-testid="dialog-confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></section>',
  },
}));

const choices = (overrides = {}) => ({
  models: [],
  inboxes: [
    { id: 15, name: 'WhatsApp Vendas' },
    { id: 7, name: 'Site' },
  ],
  statuses: ['open', 'pending'],
  limit: 3000,
  blocked_reason: null,
  run: null,
  ...overrides,
});

const estimate = (overrides = {}) => ({
  count: 12,
  queued: 12,
  limit: 3000,
  options: [
    { provider: 'openai', model: 'gpt-4.1-mini', total_cents: 123 },
    {
      provider: 'openai',
      model: 'gpt-4.1',
      total_cents: 615,
      default: true,
    },
  ],
  remaining_cents: null,
  blocked_reason: null,
  running: false,
  ...overrides,
});

const mounted = [];
const openDialog = async (args = {}) => {
  const wrapper = mount(PendingAnalysisDialog, {
    global: { stubs: { Spinner: true } },
  });
  mounted.push(wrapper);
  wrapper.vm.open(args);
  await flushPromises();
  return wrapper;
};
const confirmButton = wrapper => wrapper.find('[data-testid="dialog-confirm"]');

beforeEach(() => {
  CrmConversationAnalysesAPI.choices.mockResolvedValue({ data: choices() });
  CrmConversationAnalysesAPI.estimate.mockResolvedValue({ data: estimate() });
  CrmConversationAnalysesAPI.analyzeMany.mockResolvedValue({
    data: { queued: 12, run: { id: 9, status: 'running' } },
  });
});

afterEach(() => {
  mounted.splice(0).forEach(wrapper => wrapper.unmount());
  vi.useRealTimers();
});

describe('PendingAnalysisDialog', () => {
  it('shows how many conversations and the cost before asking for a yes', async () => {
    const wrapper = await openDialog({ ids: [4, 5] });

    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenCalledWith({
      ids: [4, 5],
      again: false,
    });
    expect(wrapper.find('h2').text()).toBe('Analisar 2 conversas selecionadas');
    // Picked by the conversations: no inbox or period to choose.
    expect(
      wrapper.find('[data-testid="pending-analysis-inbox"]').exists()
    ).toBe(false);
    expect(wrapper.find('[data-testid="pending-analysis-count"]').text()).toBe(
      '12 conversas para analisar'
    );
    // The default model of the account comes first.
    expect(
      wrapper.find('[data-testid="pending-analysis-model"]').element.value
    ).toBe('openai|gpt-4.1');
    expect(
      wrapper.find('[data-testid="pending-analysis-cost"]').text()
    ).toMatch(/^Custo estimado: .*6,15$/);
    expect(wrapper.text()).toContain(
      'A IA só lê as conversas: não manda mensagem ao cliente e não muda o status.'
    );
    expect(confirmButton(wrapper).text()).toBe('Analisar');
    expect(CrmConversationAnalysesAPI.analyzeMany).not.toHaveBeenCalled();
  });

  it('starts the analysis with the chosen model and tells the page', async () => {
    const wrapper = await openDialog({ ids: [4, 5] });

    await wrapper
      .find('[data-testid="pending-analysis-model"]')
      .setValue('openai|gpt-4.1-mini');
    expect(
      wrapper.find('[data-testid="pending-analysis-cost"]').text()
    ).toMatch(/1,23$/);
    await confirmButton(wrapper).trigger('click');
    await flushPromises();

    expect(CrmConversationAnalysesAPI.analyzeMany).toHaveBeenCalledWith(
      { ids: [4, 5], again: false },
      { provider: 'openai', model: 'gpt-4.1-mini' }
    );
    expect(useAlert).toHaveBeenCalledWith('A IA vai analisar 12 conversas.');
    expect(wrapper.emitted('started')).toEqual([
      [{ id: 9, status: 'running' }],
    ]);
    expect(wrapper.find('[data-testid="dialog"]').exists()).toBe(false);
  });

  it('estimates again after the inboxes, period or "again" change', async () => {
    const wrapper = await openDialog();
    vi.useFakeTimers();

    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenLastCalledWith({
      inboxIds: [],
      since: '',
      until: '',
      statuses: ['open', 'pending'],
      again: false,
    });
    await wrapper
      .findAll('[data-testid="pending-analysis-inbox"] input')[0]
      .setValue(true);
    await wrapper
      .find('[data-testid="pending-analysis-since"]')
      .setValue('2026-12-01');
    await wrapper
      .find('[data-testid="pending-analysis-status-pending"] input')
      .setValue(false);
    await wrapper.find('[data-testid="pending-analysis-again"]').setValue(true);
    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenCalledTimes(1);

    await vi.advanceTimersByTimeAsync(400);
    await flushPromises();

    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenCalledTimes(2);
    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenLastCalledWith({
      inboxIds: [15],
      since: '2026-12-01',
      until: '',
      statuses: ['open'],
      again: true,
    });
  });

  it('says when only part fits and what is left of the month limit', async () => {
    CrmConversationAnalysesAPI.estimate.mockResolvedValue({
      data: estimate({ count: 4200, queued: 3000, remaining_cents: 500 }),
    });
    const wrapper = await openDialog();

    expect(
      wrapper.find('[data-testid="pending-analysis-limit"]').text()
    ).toContain('4200 conversas se encaixam');
    expect(
      wrapper.find('[data-testid="pending-analysis-remaining"]').text()
    ).toContain('passa do que resta');
  });

  it('does not start while the AI is blocked', async () => {
    CrmConversationAnalysesAPI.estimate.mockResolvedValue({
      data: estimate({ blocked_reason: 'over_budget' }),
    });
    const wrapper = await openDialog({ ids: [4] });

    expect(
      wrapper.find('[data-testid="pending-analysis-blocked"]').exists()
    ).toBe(true);
    expect(confirmButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('does not start a second one while one is running', async () => {
    CrmConversationAnalysesAPI.choices.mockResolvedValue({
      data: choices({ run: { id: 3, status: 'running' } }),
    });
    const wrapper = await openDialog();

    expect(
      wrapper.find('[data-testid="pending-analysis-running"]').text()
    ).toBe('Já há uma análise em andamento. Espere terminar ou cancele.');
    expect(confirmButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('cannot start when nothing is left to analyse', async () => {
    CrmConversationAnalysesAPI.estimate.mockResolvedValue({
      data: estimate({ count: 0, queued: 0 }),
    });
    const wrapper = await openDialog();

    expect(wrapper.find('[data-testid="pending-analysis-count"]').text()).toBe(
      'Nenhuma conversa para analisar com essas escolhas.'
    );
    expect(wrapper.find('[data-testid="pending-analysis-cost"]').exists()).toBe(
      false
    );
    expect(confirmButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('shows the reason from the server when starting fails', async () => {
    CrmConversationAnalysesAPI.analyzeMany.mockRejectedValue({
      response: { data: { error: 'running' } },
    });
    const wrapper = await openDialog({ ids: [4] });

    await confirmButton(wrapper).trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'Já há uma análise em andamento. Espere terminar ou cancele.'
    );
    expect(wrapper.emitted('started')).toBeUndefined();
    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenCalledTimes(2);
  });

  it('shows an error when the choices do not load', async () => {
    CrmConversationAnalysesAPI.choices.mockRejectedValue(new Error('offline'));
    const wrapper = await openDialog();

    expect(
      wrapper.find('[data-testid="pending-analysis-load-error"]').text()
    ).toBe('Não foi possível analisar. Tente de novo.');
  });
});
