import {
  WAITING_VIEW,
  buildVolumeChart,
  buildWaitingChart,
  volumeTotal,
} from '../inboxSummaryCharts';

describe('inboxSummaryCharts', () => {
  describe('buildVolumeChart', () => {
    it('labels the days of the last 7 days as day/month', () => {
      const chart = buildVolumeChart(
        [
          { at: '2026-12-16', count: 2 },
          { at: '2026-12-17', count: 5 },
        ],
        'last_7d',
        { label: 'Avisos', locale: 'pt_BR' }
      );

      expect(chart.categories).toEqual(['16/12', '17/12']);
      expect(chart.series).toEqual([
        expect.objectContaining({
          id: 'volume',
          label: 'Avisos',
          data: [2, 5],
        }),
      ]);
    });

    it('labels the hours of the last 24 hours', () => {
      const chart = buildVolumeChart(
        [{ at: '2026-12-17T12:00:00Z', count: 1 }],
        'last_24h',
        { label: 'Avisos', locale: 'pt_BR' }
      );

      expect(chart.categories).toEqual(['12:00']);
      expect(chart.series[0].data).toEqual([1]);
    });

    it('returns nothing when the period has no notification', () => {
      expect(
        buildVolumeChart([{ at: '2026-12-17', count: 0 }], 'last_7d', {
          label: 'Avisos',
        })
      ).toBeNull();
      expect(
        buildVolumeChart(undefined, 'last_24h', { label: 'x' })
      ).toBeNull();
    });
  });

  it('adds up the notifications of the period', () => {
    expect(volumeTotal([{ count: 2 }, { count: 3 }, {}])).toBe(5);
    expect(volumeTotal(null)).toBe(0);
  });

  describe('buildWaitingChart', () => {
    const labels = {
      under_1h: '< 1 h',
      '1h_4h': '1–4 h',
      '4h_24h': '4–24 h',
      over_24h: '> 24 h',
    };

    it('keeps the age groups in order, with zero for missing ones', () => {
      const chart = buildWaitingChart(
        [
          { key: 'over_24h', count: 1 },
          { key: 'under_1h', count: 3 },
        ],
        { label: 'Conversas', labels }
      );

      expect(chart.categories).toEqual(['< 1 h', '1–4 h', '4–24 h', '> 24 h']);
      expect(chart.series[0].data).toEqual([3, 0, 0, 1]);
    });

    it('returns nothing when no conversation is waiting', () => {
      expect(buildWaitingChart([], { label: 'x', labels })).toBeNull();
    });
  });

  it('opens the list of conversations waiting for a reply', () => {
    expect(WAITING_VIEW).toEqual({ tab: 'all', reasons: ['waiting'] });
  });
});
