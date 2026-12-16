import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import TaskCard from './TaskCard.vue';

const store = createStore({
  getters: {
    'inboxes/getInbox': () => () => ({}),
  },
});

const buildTask = (attributes = {}) => ({
  id: 1,
  funnel_id: 3,
  stage_id: 5,
  title: 'Proposta para a Acme',
  priority: null,
  due_at: null,
  closed_at: null,
  stage_entered_at: '2026-12-13T12:00:00Z',
  assignee: null,
  contact: { id: 9, name: 'Maria Souza' },
  conversation: { id: 40, display_id: 12, inbox_id: 2, status: 'open' },
  ...attributes,
});

const mountCard = task =>
  mount(TaskCard, {
    props: { task },
    global: { plugins: [store] },
  });

const dueChip = wrapper => wrapper.find('[data-due-state]');

describe('TaskCard', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-12-15T12:00:00Z'));
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('shows a red due chip when the task is late', () => {
    const chip = dueChip(
      mountCard(buildTask({ due_at: '2026-12-14T09:00:00Z' }))
    );

    expect(chip.attributes('data-due-state')).toBe('overdue');
    expect(chip.classes()).toContain('text-n-ruby-11');
  });

  it('shows an amber due chip when the task is due today', () => {
    const chip = dueChip(
      mountCard(buildTask({ due_at: '2026-12-15T17:00:00Z' }))
    );

    expect(chip.attributes('data-due-state')).toBe('today');
    expect(chip.classes()).toContain('text-n-amber-11');
  });

  it('keeps the due chip neutral when the task is already closed', () => {
    const chip = dueChip(
      mountCard(
        buildTask({
          due_at: '2026-12-01T09:00:00Z',
          closed_at: '2026-12-02T09:00:00Z',
        })
      )
    );

    expect(chip.attributes('data-due-state')).toBe('closed');
    expect(chip.classes()).not.toContain('text-n-ruby-11');
    expect(chip.classes()).not.toContain('text-n-amber-11');
  });

  it('has no due chip when the task has no due date', () => {
    expect(dueChip(mountCard(buildTask())).exists()).toBe(false);
  });

  it('shows the priority chip in neutral colors, even when urgent', () => {
    const wrapper = mountCard(buildTask({ priority: 'urgent' }));
    const html = wrapper.html();

    expect(wrapper.text()).toContain('CRM_FUNNELS.PRIORITIES.URGENT');
    expect(html).not.toContain('n-ruby');
    expect(html).not.toContain('n-amber');
  });

  it('shows the contact name and opens the task on click and on Enter', async () => {
    const task = buildTask();
    const wrapper = mountCard(task);

    expect(wrapper.text()).toContain('Maria Souza');
    await wrapper.trigger('click');
    await wrapper.trigger('keydown', { key: 'Enter' });

    expect(wrapper.emitted('open')).toEqual([[task], [task]]);
  });

  it('falls back to the conversation number when there is no contact', () => {
    const wrapper = mountCard(buildTask({ contact: null }));

    expect(wrapper.text()).toContain('CRM_FUNNELS.CARD.CONVERSATION');
  });
});
