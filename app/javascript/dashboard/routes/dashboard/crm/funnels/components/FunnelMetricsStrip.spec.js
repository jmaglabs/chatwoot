import { mount } from '@vue/test-utils';
import FunnelMetricsStrip from './FunnelMetricsStrip.vue';

const mountStrip = () =>
  mount(FunnelMetricsStrip, {
    props: {
      metrics: { open_tasks: 4, win_rate: 50, avg_time_to_win: 3600 },
      stages: [],
      period: 30,
    },
  });

describe('FunnelMetricsStrip', () => {
  it('starts folded on phones and always shows the numbers from md up', () => {
    const wrapper = mountStrip();
    const body = wrapper.find('[data-test="metrics-body"]');
    const periods = wrapper.find('[data-test="metrics-period"]');

    expect(
      wrapper.find('[data-test="metrics-toggle"]').attributes('aria-expanded')
    ).toBe('false');
    expect(body.classes()).toEqual(
      expect.arrayContaining(['hidden', 'md:flex'])
    );
    expect(periods.classes()).toEqual(
      expect.arrayContaining(['hidden', 'md:flex'])
    );
  });

  it('opens and folds again with one tap on the title', async () => {
    const wrapper = mountStrip();
    const toggle = wrapper.find('[data-test="metrics-toggle"]');

    await toggle.trigger('click');

    expect(toggle.attributes('aria-expanded')).toBe('true');
    expect(wrapper.find('[data-test="metrics-body"]').classes()).toContain(
      'flex'
    );
    expect(wrapper.find('[data-test="metrics-body"]').classes()).not.toContain(
      'hidden'
    );
    expect(wrapper.find('[data-test="metrics-period"]').classes()).toContain(
      'flex'
    );

    await toggle.trigger('click');

    expect(toggle.attributes('aria-expanded')).toBe('false');
    expect(wrapper.find('[data-test="metrics-body"]').classes()).toContain(
      'hidden'
    );
  });
});
