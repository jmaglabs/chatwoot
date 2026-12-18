import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import InboxSummaryCharts from '../InboxSummaryCharts.vue';

withFullI18n('pt_BR');

const BarChartStub = {
  name: 'BarChart',
  props: { data: Object, ariaLabel: String, clickable: Boolean },
  emits: ['itemClick'],
  template: '<button data-bar-chart @click="$emit(\'itemClick\', {})" />',
};

const SUMMARY = {
  waiting: {
    count: 4,
    buckets: [
      { key: 'under_1h', count: 1 },
      { key: '1h_4h', count: 0 },
      { key: '4h_24h', count: 2 },
      { key: 'over_24h', count: 1 },
    ],
  },
  volume: {
    last_24h: [
      { at: '2026-12-17T10:00:00Z', count: 1 },
      { at: '2026-12-17T11:00:00Z', count: 2 },
    ],
    last_7d: [
      { at: '2026-12-16', count: 4 },
      { at: '2026-12-17', count: 6 },
    ],
  },
};

const mountCharts = summary =>
  mount(InboxSummaryCharts, {
    props: { summary },
    global: { stubs: { BarChart: BarChartStub } },
  });

const chartIn = (wrapper, key) =>
  wrapper
    .get(`[data-summary-chart="${key}"]`)
    .findComponent({ name: 'BarChart' });

describe('InboxSummaryCharts', () => {
  it('shows the notifications of the last 24 hours with the total', () => {
    const wrapper = mountCharts(SUMMARY);
    const volume = wrapper.get('[data-summary-chart="volume"]');

    expect(volume.text()).toContain('Avisos recebidos');
    expect(volume.text()).toContain('3');
    expect(chartIn(wrapper, 'volume').props('data').series[0].data).toEqual([
      1, 2,
    ]);
  });

  it('switches the volume to the last 7 days', async () => {
    const wrapper = mountCharts(SUMMARY);

    await wrapper.get('[data-summary-period="last_7d"]').trigger('click');

    expect(
      wrapper.get('[data-summary-period="last_7d"]').attributes('aria-pressed')
    ).toBe('true');
    expect(chartIn(wrapper, 'volume').props('data').categories).toEqual([
      '16/12',
      '17/12',
    ]);
    expect(wrapper.get('[data-summary-chart="volume"]').text()).toContain('10');
  });

  it('opens the waiting list from a bar or from "Ver lista"', async () => {
    const wrapper = mountCharts(SUMMARY);
    const waiting = chartIn(wrapper, 'waiting');

    expect(waiting.props('clickable')).toBe(true);
    expect(waiting.props('data').series[0].data).toEqual([1, 0, 2, 1]);

    await waiting.trigger('click');
    await wrapper.get('[data-summary-chart-open="waiting"]').trigger('click');

    expect(wrapper.emitted('select')).toEqual([
      [{ tab: 'all', reasons: ['waiting'] }],
      [{ tab: 'all', reasons: ['waiting'] }],
    ]);
  });

  it('explains when there is nothing to draw', () => {
    const wrapper = mountCharts({
      waiting: { count: 0, buckets: [] },
      volume: { last_24h: [], last_7d: [] },
    });

    expect(wrapper.findAll('[data-summary-chart-empty]')).toHaveLength(2);
    expect(wrapper.text()).toContain('Nenhum aviso neste período.');
    expect(wrapper.text()).toContain('Nenhuma conversa esperando resposta.');
    expect(wrapper.find('[data-summary-chart-open]').exists()).toBe(false);
    expect(wrapper.classes()).toContain('md:grid-cols-2');
  });

  it('does not put an empty box next to a drawn chart', () => {
    const wrapper = mountCharts({
      ...SUMMARY,
      waiting: { count: 0, buckets: [] },
    });

    expect(wrapper.classes()).not.toContain('md:grid-cols-2');
    expect(wrapper.findAll('[data-summary-chart-empty]')).toHaveLength(1);
  });
});
