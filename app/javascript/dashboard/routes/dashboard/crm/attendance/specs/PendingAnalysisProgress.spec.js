import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import PendingAnalysisProgress from '../PendingAnalysisProgress.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/crmConversationAnalyses', () => ({
  default: { progress: vi.fn(), cancel: vi.fn() },
}));

const run = (overrides = {}) => ({
  id: 9,
  status: 'running',
  processed: 3,
  total: 10,
  analysed: 3,
  failed: 0,
  cancelled: false,
  skip_reason: null,
  cost_cents: 42,
  ...overrides,
});

const mounted = [];
const mountProgress = async () => {
  const wrapper = mount(PendingAnalysisProgress);
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};
const banner = wrapper =>
  wrapper.find('[data-testid="pending-analysis-progress"]');
const text = wrapper =>
  wrapper.find('[data-testid="pending-analysis-text"]').text();

beforeEach(() => {
  sessionStorage.clear();
  CrmConversationAnalysesAPI.progress.mockResolvedValue({
    data: { run: null },
  });
});

afterEach(() => {
  mounted.splice(0).forEach(wrapper => wrapper.unmount());
  vi.useRealTimers();
});

describe('PendingAnalysisProgress', () => {
  it('shows nothing when there was never a run', async () => {
    const wrapper = await mountProgress();

    expect(banner(wrapper).exists()).toBe(false);
  });

  it('shows how far it is and checks again until it ends', async () => {
    vi.useFakeTimers();
    CrmConversationAnalysesAPI.progress
      .mockResolvedValueOnce({ data: { run: run() } })
      .mockResolvedValueOnce({
        data: {
          run: run({ status: 'ok', processed: 10, analysed: 9, failed: 1 }),
        },
      });
    const wrapper = await mountProgress();

    expect(banner(wrapper).attributes('data-status')).toBe('running');
    expect(text(wrapper)).toBe('A IA está analisando as conversas: 3 de 10');
    expect(
      wrapper.find('[role="progressbar"]').attributes('aria-valuenow')
    ).toBe('30');

    await vi.advanceTimersByTimeAsync(5000);
    await flushPromises();

    expect(CrmConversationAnalysesAPI.progress).toHaveBeenCalledTimes(2);
    expect(text(wrapper)).toBe(
      'Análise concluída: 9 de 10 conversas analisadas.'
    );
    expect(banner(wrapper).text()).toContain('1 com erro');
    expect(wrapper.emitted('finished')).toHaveLength(1);

    await vi.advanceTimersByTimeAsync(20000);
    expect(CrmConversationAnalysesAPI.progress).toHaveBeenCalledTimes(2);
  });

  it('cancels the run', async () => {
    CrmConversationAnalysesAPI.progress.mockResolvedValue({
      data: { run: run() },
    });
    CrmConversationAnalysesAPI.cancel.mockResolvedValue({
      data: { run: run({ status: 'ok', cancelled: true }) },
    });
    const wrapper = await mountProgress();

    await wrapper
      .find('[data-testid="pending-analysis-cancel"]')
      .trigger('click');
    await flushPromises();

    expect(CrmConversationAnalysesAPI.cancel).toHaveBeenCalled();
    expect(text(wrapper)).toBe('Análise cancelada: 3 de 10 conversas lidas.');
    expect(wrapper.emitted('finished')).toHaveLength(1);
  });

  it('tells when cancelling fails', async () => {
    CrmConversationAnalysesAPI.progress.mockResolvedValue({
      data: { run: run() },
    });
    CrmConversationAnalysesAPI.cancel.mockRejectedValue(new Error('offline'));
    const wrapper = await mountProgress();

    await wrapper
      .find('[data-testid="pending-analysis-cancel"]')
      .trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'Não foi possível analisar. Tente de novo.'
    );
    expect(banner(wrapper).attributes('data-status')).toBe('running');
  });

  it('says why a run stopped', async () => {
    CrmConversationAnalysesAPI.progress.mockResolvedValue({
      data: { run: run({ status: 'skipped', skip_reason: 'disabled' }) },
    });
    const wrapper = await mountProgress();

    expect(text(wrapper)).toMatch(/^Análise parada em 3 de 10: \S/);
    expect(
      wrapper.find('[data-testid="pending-analysis-cancel"]').exists()
    ).toBe(false);
  });

  it('says that the provider refused the key', async () => {
    CrmConversationAnalysesAPI.progress.mockResolvedValue({
      data: { run: run({ status: 'skipped', skip_reason: 'unauthorized' }) },
    });

    expect(text(await mountProgress())).toContain('key');
  });

  it('tracks a run started in the dialog', async () => {
    const wrapper = await mountProgress();

    wrapper.vm.track(run({ processed: 0, total: 12 }));
    await flushPromises();

    expect(text(wrapper)).toBe('A IA está analisando as conversas: 0 de 12');
  });

  it('keeps a finished run hidden after it is closed', async () => {
    CrmConversationAnalysesAPI.progress.mockResolvedValue({
      data: { run: run({ status: 'ok', processed: 10, analysed: 10 }) },
    });
    const wrapper = await mountProgress();

    await wrapper
      .find('[data-testid="pending-analysis-dismiss"]')
      .trigger('click');
    expect(banner(wrapper).exists()).toBe(false);

    const again = await mountProgress();
    expect(banner(again).exists()).toBe(false);
  });
});
