import { mount } from '@vue/test-utils';
import TaskDueChip from './TaskDueChip.vue';

const mountChip = props => mount(TaskDueChip, { props });

describe('TaskDueChip', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-12-15T12:00:00Z'));
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('is red when the task is late', () => {
    const chip = mountChip({ dueAt: '2026-12-14T18:00:00Z' }).get('span');

    expect(chip.attributes('data-due-state')).toBe('overdue');
    expect(chip.classes()).toContain('text-n-ruby-11');
    expect(chip.classes()).not.toContain('text-n-amber-11');
  });

  it('is amber when the task is due later today', () => {
    const chip = mountChip({ dueAt: '2026-12-15T18:00:00Z' }).get('span');

    expect(chip.attributes('data-due-state')).toBe('today');
    expect(chip.classes()).toContain('text-n-amber-11');
    expect(chip.classes()).not.toContain('text-n-ruby-11');
  });

  it('stays neutral for later dates and for closed tasks', () => {
    const upcoming = mountChip({ dueAt: '2026-12-20T09:00:00Z' }).get('span');
    const closed = mountChip({
      dueAt: '2026-12-01T09:00:00Z',
      closed: true,
    }).get('span');

    expect(upcoming.attributes('data-due-state')).toBe('upcoming');
    expect(closed.attributes('data-due-state')).toBe('closed');
    [upcoming, closed].forEach(chip => {
      expect(chip.classes()).toContain('text-n-slate-11');
      expect(chip.classes()).not.toContain('text-n-ruby-11');
      expect(chip.classes()).not.toContain('text-n-amber-11');
    });
  });
});
