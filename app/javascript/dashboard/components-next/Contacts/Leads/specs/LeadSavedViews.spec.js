import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmLeadViewsAPI from 'dashboard/api/crmLeadViews';
import LeadSavedViews from '../LeadSavedViews.vue';

const { alert, DialogStub } = vi.hoisted(() => ({
  alert: vi.fn(),
  DialogStub: {
    name: 'Dialog',
    props: ['title'],
    emits: ['confirm'],
    methods: { open: () => {}, close: () => {} },
    template: '<div><slot /></div>',
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmLeadViews', () => ({
  default: { get: vi.fn(), create: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: DialogStub,
}));
withFullI18n('pt_BR');

// Fictitious views only.
const VIEWS = [
  {
    id: 1,
    name: 'Quentes',
    filters: { tab: 'hot' },
    shared: false,
    can_manage: true,
  },
  {
    id: 2,
    name: 'Prospecção',
    filters: { lead_origin: 'prospector' },
    shared: true,
    can_manage: false,
  },
];

const OPEN = { situation: '', origin: '', next_step: '' };

describe('LeadSavedViews', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmLeadViewsAPI.get.mockResolvedValue({ data: { payload: VIEWS } });
  });

  const mountViews = async (current = OPEN) => {
    const wrapper = mount(LeadSavedViews, {
      props: { current },
    });
    await flushPromises();
    return wrapper;
  };
  const dialog = (wrapper, title) =>
    wrapper
      .findAllComponents({ name: 'Dialog' })
      .find(item => item.props('title') === title);

  it('lists the views and applies the one picked', async () => {
    const wrapper = await mountViews();
    const select = wrapper.get('[data-testid="lead-saved-views"] select');
    expect(select.findAll('option').map(option => option.text())).toEqual([
      'Visões salvas',
      'Quentes',
      'Prospecção (equipe)',
    ]);

    await select.setValue('2');
    expect(wrapper.emitted('apply')).toEqual([
      [{ situation: '', origin: 'prospector', next_step: '' }],
    ]);
  });

  it('saves the list now under a name, shared with the team', async () => {
    CrmLeadViewsAPI.create.mockResolvedValue({ data: {} });
    const wrapper = await mountViews({
      situation: 'cold',
      origin: '',
      next_step: 'none',
    });
    await wrapper.get('[data-testid="lead-view-save"]').trigger('click');
    const save = dialog(wrapper, 'Salvar visão');

    save.vm.$emit('confirm');
    await flushPromises();
    expect(CrmLeadViewsAPI.create).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Dê um nome para a visão.');

    await wrapper
      .get('input[data-testid="lead-view-name"]')
      .setValue(' Frios ');
    await wrapper.get('[data-testid="lead-view-shared"] input').setValue(true);
    save.vm.$emit('confirm');
    await flushPromises();
    expect(CrmLeadViewsAPI.create).toHaveBeenCalledWith({
      name: 'Frios',
      shared: true,
      filters: { tab: 'cold', lead_next_step: 'none' },
    });
    expect(alert).toHaveBeenCalledWith('Visão salva');
    expect(CrmLeadViewsAPI.get).toHaveBeenCalledTimes(2);
  });

  it('shows the message of the server when it refuses', async () => {
    CrmLeadViewsAPI.create.mockRejectedValue({
      response: { data: { message: 'Você já tem 30 visões salvas.' } },
    });
    const wrapper = await mountViews({ ...OPEN, origin: 'rule' });
    await wrapper.get('[data-testid="lead-view-save"]').trigger('click');
    await wrapper.get('input[data-testid="lead-view-name"]').setValue('Regras');
    dialog(wrapper, 'Salvar visão').vm.$emit('confirm');
    await flushPromises();
    expect(wrapper.text()).toContain('Você já tem 30 visões salvas.');
  });

  it('deletes only a view the person can manage', async () => {
    CrmLeadViewsAPI.delete.mockResolvedValue({});
    const shared = await mountViews({ ...OPEN, origin: 'prospector' });
    expect(shared.find('[data-testid="lead-view-delete"]').exists()).toBe(
      false
    );
    expect(shared.find('[data-testid="lead-view-save"]').exists()).toBe(false);

    const own = await mountViews({ ...OPEN, situation: 'hot' });
    await own.get('[data-testid="lead-view-delete"]').trigger('click');
    dialog(own, 'Excluir a visão "Quentes"?').vm.$emit('confirm');
    await flushPromises();
    expect(CrmLeadViewsAPI.delete).toHaveBeenCalledWith(1);
    expect(alert).toHaveBeenCalledWith('Visão excluída');
  });
});
