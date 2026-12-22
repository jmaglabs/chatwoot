import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactAPI from 'dashboard/api/contacts';
import { emitter } from 'shared/helpers/mitt';
import LeadRecord from '../LeadRecord.vue';
import { LEAD_CHANGED_EVENT } from '../lead';

const { alert, canEdit, moduleOn } = vi.hoisted(() => ({
  alert: vi.fn(),
  canEdit: { value: true },
  moduleOn: { value: true },
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => canEdit.value }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isModuleOn: () => moduleOn.value,
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/contacts', () => ({
  default: { getLead: vi.fn(), updateLead: vi.fn() },
}));

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const RECORD = {
  contact_id: 5,
  lead: true,
  origin: 'prospector',
  origin_name: null,
  marked_at: '2026-12-16T12:00:00Z',
  status: 'qualified',
  temperature: 'hot',
  temperature_auto: false,
  last_contact_message_at: null,
  interest: 'Plano anual',
  estimated_value_cents: 250000,
  next_step: 'Enviar proposta',
  next_step_at: '2020-01-10T15:00:00Z',
  next_step_overdue: true,
  expected_close_on: '2027-01-31',
  owner: { id: 1, available_name: 'Ana' },
  card_totals: { open: 150000, won: 70000 },
  cards: [
    {
      id: 9,
      title: '[TESTE] Proposta',
      funnel_id: 3,
      funnel_name: 'Vendas',
      stage_name: 'Proposta',
      stage_kind: 'open',
      value_cents: 150000,
      closed_at: null,
      updated_at: '2026-12-20T10:00:00Z',
    },
  ],
  history: [
    {
      id: 2,
      field: 'temperature',
      from: 'warm',
      to: 'hot',
      reason: 'auto_contact_message',
      reason_text: null,
      changed_at: '2026-12-20T10:00:00Z',
      user_name: null,
      task_title: null,
    },
    {
      id: 1,
      field: 'status',
      from: 'new',
      to: 'qualified',
      reason: null,
      reason_text: null,
      changed_at: '2026-12-19T10:00:00Z',
      user_name: 'Ana',
      task_title: null,
    },
  ],
};

const mountRecord = async () => {
  const wrapper = mount(LeadRecord, {
    props: { contactId: 5 },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const field = (wrapper, name) =>
  wrapper.get(`[data-testid="lead-record-${name}"]`);
const input = (wrapper, name) =>
  wrapper.get(`input[data-testid="lead-record-${name}"]`);

describe('LeadRecord', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    canEdit.value = true;
    moduleOn.value = true;
    ContactAPI.getLead.mockResolvedValue({ data: RECORD });
  });

  it('shows the summary, the deals and the history of the lead', async () => {
    const wrapper = await mountRecord();

    expect(ContactAPI.getLead).toHaveBeenCalledWith(5, { details: true });
    expect(field(wrapper, 'owner').text()).toContain('Ana');
    expect(field(wrapper, 'last-message').text()).toContain(
      'Nenhuma mensagem ainda'
    );
    expect(field(wrapper, 'open-value').text()).toMatch(/1\.500,00/);
    expect(field(wrapper, 'won-value').text()).toMatch(/700,00/);

    const cards = field(wrapper, 'cards');
    expect(cards.text()).toContain('[TESTE] Proposta');
    expect(cards.text()).toContain('Vendas › Proposta');
    expect(cards.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_funnel_task',
      params: { funnelId: 3, taskId: 9 },
    });

    const history = field(wrapper, 'history').findAll('li');
    expect(history).toHaveLength(2);
    expect(history[0].text()).toContain('Morno → Quente');
    expect(history[1].text()).toContain('Por Ana');
  });

  it('fills the form and warns when the next step is late', async () => {
    const wrapper = await mountRecord();

    expect(input(wrapper, 'interest').element.value).toBe('Plano anual');
    expect(input(wrapper, 'value').element.value).toBe('2500,00');
    expect(input(wrapper, 'close').element.value).toBe('2027-01-31');
    expect(wrapper.text()).toContain('A data do próximo passo já passou.');
  });

  it('saves the fields and tells the Lead switch', async () => {
    const saved = { ...RECORD, interest: 'Plano mensal', next_step_at: null };
    ContactAPI.updateLead.mockResolvedValue({ data: saved });
    const emitted = vi.fn();
    emitter.on(LEAD_CHANGED_EVENT, emitted);
    const wrapper = await mountRecord();

    await input(wrapper, 'interest').setValue('  Plano mensal ');
    await input(wrapper, 'value').setValue('1.234,50');
    await input(wrapper, 'next-step-at').setValue('');
    await field(wrapper, 'form').trigger('submit');
    await flushPromises();

    expect(ContactAPI.updateLead).toHaveBeenCalledWith(5, {
      interest: 'Plano mensal',
      estimated_value_cents: 123450,
      next_step: 'Enviar proposta',
      next_step_at: null,
      expected_close_on: '2027-01-31',
    });
    expect(emitted).toHaveBeenCalledWith({ contactId: 5, source: 'record' });
    expect(alert).toHaveBeenCalledWith('Ficha do lead salva.');
    expect(ContactAPI.getLead).toHaveBeenCalledTimes(1);
    emitter.off(LEAD_CHANGED_EVENT, emitted);
  });

  it('does not save a wrong value', async () => {
    const wrapper = await mountRecord();

    await input(wrapper, 'value').setValue('abc');

    expect(wrapper.text()).toContain('Informe um valor entre 0 e 1 bilhão.');
    expect(field(wrapper, 'save').attributes('disabled')).toBeDefined();
    await field(wrapper, 'form').trigger('submit');
    expect(ContactAPI.updateLead).not.toHaveBeenCalled();
  });

  it('is read only for who cannot edit contacts', async () => {
    canEdit.value = false;
    const wrapper = await mountRecord();

    expect(input(wrapper, 'interest').attributes('disabled')).toBeDefined();
    expect(wrapper.find('[data-testid="lead-record-save"]').exists()).toBe(
      false
    );
  });

  it('reloads when the Lead switch changes the same contact', async () => {
    await mountRecord();

    emitter.emit(LEAD_CHANGED_EVENT, { contactId: 5, source: 'toggle' });
    emitter.emit(LEAD_CHANGED_EVENT, { contactId: 7, source: 'toggle' });
    await flushPromises();

    expect(ContactAPI.getLead).toHaveBeenCalledTimes(2);
  });

  it('shows nothing for a contact that is not a lead or without the module', async () => {
    ContactAPI.getLead.mockResolvedValue({
      data: { contact_id: 5, lead: false },
    });
    const notLead = await mountRecord();
    expect(notLead.find('[data-testid="lead-record"]').exists()).toBe(false);

    moduleOn.value = false;
    ContactAPI.getLead.mockClear();
    const noModule = await mountRecord();
    expect(noModule.find('[data-testid="lead-record"]').exists()).toBe(false);
    expect(ContactAPI.getLead).not.toHaveBeenCalled();
  });
});
