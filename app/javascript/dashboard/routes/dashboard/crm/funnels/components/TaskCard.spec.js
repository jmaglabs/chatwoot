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

const STAGES = [
  { id: 5, name: 'Novo lead', color: '#2781F6' },
  { id: 6, name: 'Proposta enviada', color: '#F59E0B' },
  { id: 7, name: 'Ganho', color: '#10B981' },
];

const mountCard = (task, props = {}) =>
  mount(TaskCard, {
    props: { task, ...props },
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
    const opener = wrapper.find('[data-test="task-open"]');
    await opener.trigger('click');
    await opener.trigger('keydown', { key: 'Enter' });

    expect(wrapper.emitted('open')).toEqual([[task], [task]]);
  });

  it('has no move menu when it does not know the other stages', () => {
    const wrapper = mountCard(buildTask());

    expect(wrapper.find('[data-test="task-move-toggle"]').exists()).toBe(false);
  });

  it('moves the card to another stage from its menu without opening it', async () => {
    const task = buildTask();
    const wrapper = mountCard(task, { stages: STAGES });
    const toggle = wrapper.find('[data-test="task-move-toggle"]');

    expect(toggle.attributes('aria-expanded')).toBe('false');
    expect(wrapper.find('[data-test="task-move-menu"]').exists()).toBe(false);

    await toggle.trigger('click');

    const menu = wrapper.find('[data-test="task-move-menu"]');
    const options = menu.findAll('button[data-stage-id]');
    expect(toggle.attributes('aria-expanded')).toBe('true');
    expect(options.map(option => option.text())).toEqual([
      'Proposta enviada',
      'Ganho',
    ]);

    await options[1].trigger('click');

    expect(wrapper.emitted('moveTo')).toEqual([[{ task, stageId: 7 }]]);
    expect(wrapper.emitted('open')).toBeUndefined();
    expect(wrapper.find('[data-test="task-move-menu"]').exists()).toBe(false);
  });

  it('falls back to the conversation number when there is no contact', () => {
    const wrapper = mountCard(buildTask({ contact: null }));

    expect(wrapper.text()).toContain('CRM_FUNNELS.CARD.CONVERSATION');
  });
});
