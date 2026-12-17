import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmLeadRulesAPI from 'dashboard/api/crmLeadRules';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import { ROUTES } from '../helpers/constants';
import LeadRuleExistingContacts from '../components/leadRules/LeadRuleExistingContacts.vue';
import LeadRuleForm from '../components/leadRules/LeadRuleForm.vue';
import LeadRulePage from './LeadRulePage.vue';

const { alert, push, dispatch, route } = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  dispatch: vi.fn(),
  route: { name: '', params: {}, query: {} },
}));

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title'],
    template: '<header>{{ title }}<slot name="actions" /></header>',
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: () => ref([]),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    route: reactive(route),
    accountScopedRoute: (name, params = {}) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmLeadSources', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/whatsappFlows', () => ({
  default: {
    getAll: vi.fn(() =>
      Promise.resolve({
        data: { payload: [{ id: 8, name: 'Cadastro', inbox_name: 'Oficial' }] },
      })
    ),
  },
}));
vi.mock('dashboard/api/crmLeadRules', () => ({
  default: {
    show: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
  },
}));

withFullI18n();
enableAutoUnmount(afterEach);

const RULE = {
  id: 5,
  name: 'Anúncio',
  active: true,
  incomplete: false,
  condition_type: 'whatsapp_ad',
};

const open = vi.fn();
const DialogStub = {
  name: 'Dialog',
  props: ['title'],
  emits: ['confirm'],
  methods: { open, close: vi.fn() },
  template: '<div />',
};

const mountPage = async (name, params = {}, query = {}) => {
  Object.assign(route, { name, params, query });
  const wrapper = mount(LeadRulePage, {
    global: {
      stubs: {
        RouterLink: true,
        LeadRuleForm: true,
        LeadRuleExistingContacts: true,
        Dialog: DialogStub,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('LeadRulePage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmFunnelsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 3, name: 'Vendas', stages: [] }] },
    });
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: [] } });
    CrmLeadRulesAPI.show.mockResolvedValue({ data: RULE });
  });

  it('creates a rule and opens it, without old contacts before that', async () => {
    CrmLeadRulesAPI.create.mockResolvedValue({ data: { ...RULE, id: 9 } });
    const wrapper = await mountPage(ROUTES.LEAD_RULE_NEW);
    const payload = { name: 'Anúncio', condition_type: 'whatsapp_ad' };

    expect(CrmLeadRulesAPI.show).not.toHaveBeenCalled();
    expect(wrapper.findComponent(LeadRuleExistingContacts).exists()).toBe(
      false
    );
    expect(wrapper.findComponent(LeadRuleForm).props('funnels')).toHaveLength(
      1
    );
    expect(
      wrapper.findComponent(LeadRuleForm).props('whatsappFlows')
    ).toHaveLength(1);
    wrapper.findComponent(LeadRuleForm).vm.$emit('submit', payload);
    await flushPromises();

    expect(CrmLeadRulesAPI.create).toHaveBeenCalledWith(payload);
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.LEAD_RULE,
      params: { ruleId: 9 },
    });
  });

  it('starts a new rule with the source of "Criar regra para esta fonte"', async () => {
    const wrapper = await mountPage(
      ROUTES.LEAD_RULE_NEW,
      {},
      { lead_source_id: '6' }
    );

    expect(
      wrapper.findComponent(LeadRuleForm).props('presetLeadSourceId')
    ).toBe(6);
    expect(dispatch).toHaveBeenCalledWith('agents/get');
  });

  it('ignores the source of the address when editing a rule', async () => {
    const wrapper = await mountPage(
      ROUTES.LEAD_RULE,
      { ruleId: '5' },
      { lead_source_id: '6' }
    );

    expect(
      wrapper.findComponent(LeadRuleForm).props('presetLeadSourceId')
    ).toBeNull();
  });

  it('saves a rule and shows the refusal of the server on the form', async () => {
    const wrapper = await mountPage(ROUTES.LEAD_RULE, { ruleId: '5' });
    const form = wrapper.findComponent(LeadRuleForm);
    expect(form.props('rule')).toEqual(RULE);

    CrmLeadRulesAPI.update.mockRejectedValueOnce({
      response: { data: { message: 'Name already taken' } },
    });
    form.vm.$emit('submit', { name: 'Site' });
    await flushPromises();
    expect(form.props('error')).toBe('Name already taken');

    CrmLeadRulesAPI.update.mockResolvedValueOnce({
      data: { ...RULE, name: 'Meta' },
    });
    form.vm.$emit('submit', { name: 'Meta' });
    await flushPromises();
    expect(CrmLeadRulesAPI.update).toHaveBeenLastCalledWith(5, {
      name: 'Meta',
    });
    expect(form.props('error')).toBe('');
    expect(
      wrapper.findComponent(LeadRuleExistingContacts).props('rule').name
    ).toBe('Meta');
  });

  it('warns about a rule that lost its inbox, label or source', async () => {
    CrmLeadRulesAPI.show.mockResolvedValue({
      data: { ...RULE, condition_type: 'label', incomplete: true },
    });
    const wrapper = await mountPage(ROUTES.LEAD_RULE, { ruleId: '5' });

    expect(wrapper.get('[role="alert"]').text()).toContain(
      'it marks nobody. Choose another one and save.'
    );
  });

  it('deletes only after the confirmation', async () => {
    CrmLeadRulesAPI.delete.mockResolvedValue({});
    const wrapper = await mountPage(ROUTES.LEAD_RULE, { ruleId: '5' });

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Delete rule')
      .trigger('click');
    expect(open).toHaveBeenCalled();
    expect(CrmLeadRulesAPI.delete).not.toHaveBeenCalled();

    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(CrmLeadRulesAPI.delete).toHaveBeenCalledWith(5);
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.LEAD_RULES,
      params: {},
    });
  });

  it('says when the rule no longer exists', async () => {
    CrmLeadRulesAPI.show.mockRejectedValue({ response: { status: 404 } });
    const wrapper = await mountPage(ROUTES.LEAD_RULE, { ruleId: '5' });

    expect(wrapper.text()).toContain('This rule no longer exists.');
  });
});
