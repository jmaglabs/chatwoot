import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmLeadRulesAPI from 'dashboard/api/crmLeadRules';
import { ROUTES } from '../helpers/constants';
import LeadRulesPage from './LeadRulesPage.vue';

const { alert, push } = vi.hoisted(() => ({ alert: vi.fn(), push: vi.fn() }));

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title'],
    template: '<header>{{ title }}<slot name="actions" /></header>',
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
// The temperature settings have their own spec; here they only take space.
vi.mock('../components/leadRules/LeadTemperatureSettings.vue', () => ({
  default: { name: 'LeadTemperatureSettings', template: '<div />' },
}));
vi.mock('dashboard/api/crmLeadRules', () => ({
  default: { get: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

withFullI18n();
enableAutoUnmount(afterEach);

const RULES = [
  {
    id: 5,
    name: 'Anúncio',
    active: true,
    incomplete: false,
    condition_type: 'whatsapp_ad',
    funnel_id: 3,
    funnel_name: 'Vendas',
    stage_id: null,
    stage_name: null,
  },
  {
    id: 6,
    name: 'Etiqueta antiga',
    active: false,
    incomplete: true,
    condition_type: 'label',
    label_id: null,
    label_title: null,
    funnel_id: null,
  },
  {
    id: 7,
    name: 'Orçamento',
    active: true,
    incomplete: false,
    condition_type: 'first_message',
    keyword: 'orçamento',
    funnel_id: null,
  },
];

const mountPage = async () => {
  const wrapper = mount(LeadRulesPage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

const button = (wrapper, text) =>
  wrapper.findAll('button').find(item => item.text() === text);

describe('LeadRulesPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmLeadRulesAPI.get.mockResolvedValue({ data: { payload: RULES } });
  });

  it('lists each rule with its condition, card and state', async () => {
    const wrapper = await mountPage();
    const rows = wrapper.findAll('tbody tr');

    expect(rows).toHaveLength(3);
    expect(rows[0].text()).toContain('Came from a WhatsApp ad');
    expect(rows[0].text()).toContain('Vendas · first open stage');
    expect(rows[0].get('[role="switch"]').attributes('aria-checked')).toBe(
      'true'
    );
    expect(rows[1].text()).toContain('Needs attention');
    expect(rows[1].text()).toContain('Received a label');
    expect(rows[1].text()).toContain('No card');
    expect(rows[2].text()).toContain('First message contains "orçamento"');
    expect(rows[0].findComponent(RouterLinkStub).props('to')).toEqual({
      name: ROUTES.LEAD_RULE,
      params: { accountId: 1, ruleId: 5 },
    });
  });

  it('turns a rule off', async () => {
    CrmLeadRulesAPI.update.mockResolvedValue({
      data: { ...RULES[0], active: false },
    });
    const wrapper = await mountPage();

    await wrapper.findAll('[role="switch"]')[0].trigger('click');
    await flushPromises();

    expect(CrmLeadRulesAPI.update).toHaveBeenCalledWith(5, { active: false });
    expect(alert).toHaveBeenCalledWith('Rule turned off.');
    expect(
      wrapper.findAll('[role="switch"]')[0].attributes('aria-checked')
    ).toBe('false');
  });

  it('keeps the rule off and shows the reason when the server refuses', async () => {
    CrmLeadRulesAPI.update.mockRejectedValue({
      response: { data: { message: 'Choose the label' } },
    });
    const wrapper = await mountPage();

    await wrapper.findAll('[role="switch"]')[1].trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Choose the label');
    expect(
      wrapper.findAll('[role="switch"]')[1].attributes('aria-checked')
    ).toBe('false');
  });

  it('explains what a rule is when there are none and opens the new one', async () => {
    CrmLeadRulesAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('No rules yet');
    await button(wrapper, 'New rule').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: ROUTES.LEAD_RULE_NEW,
      params: { accountId: 1 },
    });
  });

  it('offers to try again when loading fails', async () => {
    CrmLeadRulesAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Could not load the rules.'
    );
    await button(wrapper, 'Try again').trigger('click');
    await flushPromises();

    expect(wrapper.findAll('tbody tr')).toHaveLength(3);
  });
});
