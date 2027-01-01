import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiRoutinesAPI from 'dashboard/api/crmAiRoutines';
import AiRoutinesPage from '../pages/AiRoutinesPage.vue';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ alert: vi.fn(), isAdmin: true }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(mocks.isAdmin) }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiRoutines', () => ({
  default: { get: vi.fn(), create: vi.fn(), update: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { template: '<nav />' },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    emits: ['confirm'],
    methods: { open() {}, close() {} },
    template:
      '<button data-testid="confirm" @click="$emit(\'confirm\')">ok</button>',
  },
}));
vi.mock('../components/AiSetupWarning.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title'],
    template: '<div><h1>{{ title }}</h1><slot /></div>',
  },
}));

const routine = (id, extra = {}) => ({
  id,
  title: `Rotina ${id}`,
  request: 'Escreva.',
  agent_id: 3,
  frequency: 'weekly',
  weekday: 1,
  month_day: 1,
  hour: 8,
  enabled: false,
  last_run_on: null,
  last_error: null,
  ...extra,
});

const list = (payload, extra = {}) => ({
  data: { payload, max: 20, general_agent_on: true, ...extra },
});

const mountPage = async () => {
  const wrapper = mount(AiRoutinesPage, {
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('AI routines page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.isAdmin = true;
    CrmAiRoutinesAPI.get.mockResolvedValue(list([]));
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 3, name: 'Redator' }] },
    });
  });

  it('creates a routine, switched off by default', async () => {
    CrmAiRoutinesAPI.create.mockResolvedValue({
      data: routine(1, { agent_id: null }),
    });
    const wrapper = await mountPage();
    expect(find(wrapper, 'routines-empty').exists()).toBe(true);

    await find(wrapper, 'routine-new').trigger('click');
    await find(wrapper, 'routine-title').setValue('Plano da semana');
    await find(wrapper, 'routine-request').setValue('Monte o plano.');
    await find(wrapper, 'routine-form').trigger('submit');
    await flushPromises();

    expect(CrmAiRoutinesAPI.create).toHaveBeenCalledWith({
      title: 'Plano da semana',
      request: 'Monte o plano.',
      agent_id: null,
      frequency: 'weekly',
      weekday: 1,
      month_day: 1,
      hour: 8,
      enabled: false,
    });
    expect(find(wrapper, 'routine').text()).toContain('Agente geral');
    expect(find(wrapper, 'routine').text()).toContain('segunda-feira');
    expect(find(wrapper, 'routine-form').exists()).toBe(false);
  });

  it('switches on, changes and deletes a routine', async () => {
    CrmAiRoutinesAPI.get.mockResolvedValue(
      list([routine(1, { last_error: 'daily_limit' })])
    );
    CrmAiRoutinesAPI.update.mockResolvedValue({
      data: routine(1, { enabled: true, frequency: 'daily' }),
    });
    CrmAiRoutinesAPI.delete.mockResolvedValue({});
    const wrapper = await mountPage();
    expect(find(wrapper, 'routine-error').text()).toContain('20 tarefas');

    await find(wrapper, 'routine').find('[role="switch"]').trigger('click');
    await flushPromises();
    expect(CrmAiRoutinesAPI.update).toHaveBeenCalledWith(1, { enabled: true });
    expect(find(wrapper, 'routine').text()).toContain('Todo dia às 08:00');

    await find(wrapper, 'routine-edit').trigger('click');
    await find(wrapper, 'routine-form').trigger('submit');
    await flushPromises();
    expect(CrmAiRoutinesAPI.update).toHaveBeenLastCalledWith(
      1,
      expect.objectContaining({ frequency: 'daily', enabled: true })
    );

    await find(wrapper, 'routine-delete').trigger('click');
    await find(wrapper, 'confirm').trigger('click');
    await flushPromises();
    expect(CrmAiRoutinesAPI.delete).toHaveBeenCalledWith(1);
    expect(find(wrapper, 'routine').exists()).toBe(false);
  });

  it('keeps the general agent for administrators', async () => {
    mocks.isAdmin = false;
    CrmAiRoutinesAPI.get.mockResolvedValue(
      list([routine(1, { agent_id: null })], { general_agent_on: false })
    );
    const wrapper = await mountPage();

    expect(find(wrapper, 'routine').text()).toContain('desligado');
    expect(find(wrapper, 'routine-edit').exists()).toBe(false);

    await find(wrapper, 'routine-new').trigger('click');
    const options = find(wrapper, 'routine-agent').findAll('option');
    expect(options.map(option => option.text())).toEqual(['Redator']);
  });

  it('shows why a routine was refused', async () => {
    CrmAiRoutinesAPI.create.mockRejectedValue({
      response: { data: { message: 'Limite de rotinas' } },
    });
    const wrapper = await mountPage();

    await find(wrapper, 'routine-new').trigger('click');
    await find(wrapper, 'routine-title').setValue('Plano');
    await find(wrapper, 'routine-request').setValue('Monte.');
    await find(wrapper, 'routine-form').trigger('submit');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('Limite de rotinas');
    expect(find(wrapper, 'routine-form').exists()).toBe(true);
  });
});
