import { mount } from '@vue/test-utils';
import TaskForm from './TaskForm.vue';

const ConversationPickerStub = {
  name: 'ConversationPicker',
  props: { modelValue: { type: Object, default: null } },
  emits: ['update:modelValue'],
  template: '<div />',
};

const STAGES = [
  { id: 31, name: 'Novo lead' },
  { id: 32, name: 'Proposta enviada' },
];

const AGENTS = [
  { id: 7, name: 'Ana Lima', available_name: 'Ana' },
  { id: 8, name: 'Bruno' },
];

const buildTask = (attributes = {}) => ({
  id: 70,
  title: 'Proposta para a Acme',
  description: 'Enviar até sexta',
  stage_id: 31,
  priority: null,
  due_at: null,
  // No longer one of the agents offered by the funnel.
  assignee: { id: 9, name: 'Carla' },
  conversation: { id: 400, display_id: 12, inbox_id: 2 },
  contact: { id: 5, name: 'Maria Souza' },
  ...attributes,
});

const mountForm = (props = {}) =>
  mount(TaskForm, {
    props: { stages: STAGES, agents: AGENTS, ...props },
    global: { stubs: { ConversationPicker: ConversationPickerStub } },
  });

const selects = wrapper => {
  const [stage, priority, assignee] = wrapper.findAll('select');
  return { stage, priority, assignee };
};

const submittedPayload = (wrapper, index = 0) =>
  wrapper.emitted('submit')[index][0];

describe('TaskForm', () => {
  it('starts a new task with every choice empty', () => {
    const { stage, priority, assignee } = selects(mountForm());

    expect(stage.element.value).toBe('');
    expect(priority.element.value).toBe('');
    expect(assignee.element.value).toBe('');
  });

  it('comes with the stage of the column where the user clicked "+"', () => {
    const { stage } = selects(mountForm({ initialStageId: 32 }));

    expect(stage.element.value).toBe('32');
  });

  it('asks for a title and a stage before saving', async () => {
    const wrapper = mountForm();

    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('CRM_FUNNELS.TASK.FORM.TITLE_REQUIRED');
    expect(wrapper.text()).toContain('CRM_FUNNELS.TASK.FORM.STAGE_REQUIRED');
  });

  it('sends what the user filled in', async () => {
    const wrapper = mountForm();
    const { stage, priority, assignee } = selects(wrapper);

    await wrapper.find('#crm-task-title').setValue('  Proposta para a Acme ');
    await wrapper.find('#crm-task-description').setValue('Enviar até sexta');
    await stage.setValue(32);
    await priority.setValue('high');
    await assignee.setValue(8);
    await wrapper.find('#crm-task-due').setValue('2026-12-20T14:30');
    wrapper
      .findComponent(ConversationPickerStub)
      .vm.$emit('update:modelValue', {
        displayId: 12,
        contactName: 'Maria Souza',
        inboxId: 2,
      });
    await wrapper.find('form').trigger('submit');

    expect(submittedPayload(wrapper)).toEqual({
      title: 'Proposta para a Acme',
      description: 'Enviar até sexta',
      stage_id: 32,
      priority: 'high',
      due_at: new Date('2026-12-20T14:30').toISOString(),
      assignee_id: 8,
      value_cents: null,
      conversation_display_id: 12,
    });
  });

  it('sends no priority and no assignee when none was chosen', async () => {
    const wrapper = mountForm({ initialStageId: 31 });

    await wrapper.find('#crm-task-title').setValue('Ligar para o cliente');
    await wrapper.find('form').trigger('submit');

    expect(submittedPayload(wrapper)).toEqual({
      title: 'Ligar para o cliente',
      description: '',
      stage_id: 31,
      priority: 'none',
      due_at: null,
      assignee_id: null,
      value_cents: null,
    });
  });

  it('shows the current values of an existing task', () => {
    const wrapper = mountForm({ task: buildTask() });
    const { stage, priority, assignee } = selects(wrapper);

    expect(wrapper.find('#crm-task-title').element.value).toBe(
      'Proposta para a Acme'
    );
    expect(stage.element.value).toBe('31');
    expect(priority.element.value).toBe('none');
    expect(assignee.element.value).toBe('9');
    expect(assignee.findAll('option').map(option => option.text())).toEqual([
      'CRM_FUNNELS.SELECT_PLACEHOLDER',
      'CRM_FUNNELS.UNASSIGNED',
      'Ana',
      'Bruno',
      'Carla',
    ]);
    expect(
      wrapper.findComponent(ConversationPickerStub).props('modelValue')
    ).toEqual({ displayId: 12, contactName: 'Maria Souza', inboxId: 2 });
  });

  it('only sends the conversation link when it changed', async () => {
    const wrapper = mountForm({ task: buildTask() });

    await wrapper.find('form').trigger('submit');
    expect(submittedPayload(wrapper)).not.toHaveProperty(
      'conversation_display_id'
    );
    expect(submittedPayload(wrapper)).toMatchObject({
      stage_id: 31,
      priority: 'none',
      assignee_id: 9,
    });

    wrapper
      .findComponent(ConversationPickerStub)
      .vm.$emit('update:modelValue', null);
    await wrapper.find('form').trigger('submit');
    expect(submittedPayload(wrapper, 1).conversation_display_id).toBeNull();
  });

  it('sends the value (Valor, R$) in cents', async () => {
    const wrapper = mountForm({ initialStageId: 31 });

    await wrapper.find('#crm-task-title').setValue('Venda do plano anual');
    await wrapper.find('#crm-task-value').setValue('1.500,50');
    await wrapper.find('form').trigger('submit');

    expect(submittedPayload(wrapper).value_cents).toBe(150050);
  });

  it('shows the saved value and clears it when emptied', async () => {
    const wrapper = mountForm({ task: buildTask({ value_cents: 250000 }) });
    const input = wrapper.find('#crm-task-value');

    expect(input.element.value).toBe('2500.00');
    await input.setValue('');
    await wrapper.find('form').trigger('submit');

    expect(submittedPayload(wrapper).value_cents).toBeNull();
  });

  it('refuses a value that is not money', async () => {
    const wrapper = mountForm({ initialStageId: 31 });

    await wrapper.find('#crm-task-title').setValue('Venda');
    await wrapper.find('#crm-task-value').setValue('mil reais');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('CRM_FUNNELS.TASK.FORM.VALUE_INVALID');
  });

  it('cancels without saving', async () => {
    const wrapper = mountForm();

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_FUNNELS.CANCEL')
      .trigger('click');

    expect(wrapper.emitted('cancel')).toHaveLength(1);
    expect(wrapper.emitted('submit')).toBeUndefined();
  });
});
