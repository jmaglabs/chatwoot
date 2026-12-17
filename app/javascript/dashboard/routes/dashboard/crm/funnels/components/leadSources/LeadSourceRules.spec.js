import { mount, RouterLinkStub } from '@vue/test-utils';
import { ROUTES } from '../../helpers/constants';
import LeadSourceRules from './LeadSourceRules.vue';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}, query = {}) => ({
      name,
      params: { accountId: 1, ...params },
      query: { ...query },
    }),
  }),
}));

const mountRules = source =>
  mount(LeadSourceRules, {
    props: { source },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

const links = wrapper => wrapper.findAllComponents(RouterLinkStub);

describe('LeadSourceRules', () => {
  it('warns that a source with no rule makes leads but no cards', () => {
    const wrapper = mountRules({ id: 5, rules: [] });

    expect(wrapper.find('[data-notice="no-rule"]').text()).toBe(
      'CRM_LEAD_SOURCES.RULES.NO_RULE'
    );
    expect(wrapper.find('ul').exists()).toBe(false);
    expect(wrapper.find('[data-notice="converted"]').exists()).toBe(false);
  });

  it('links to a new rule already pointing at this source', () => {
    const wrapper = mountRules({ id: 5, rules: [] });

    const create = links(wrapper).at(-1);
    expect(create.text()).toBe('CRM_LEAD_SOURCES.RULES.CREATE');
    expect(create.props('to')).toEqual({
      name: ROUTES.LEAD_RULE_NEW,
      params: { accountId: 1 },
      query: { lead_source_id: 5 },
    });
  });

  it('still warns when every rule is switched off', () => {
    const wrapper = mountRules({
      id: 5,
      rules: [{ id: 7, name: 'Site', active: false, funnel_name: 'Vendas' }],
    });

    expect(wrapper.find('[data-notice="no-rule"]').exists()).toBe(true);
    expect(wrapper.find('[data-active="false"]').text()).toBe(
      'CRM_LEAD_SOURCES.LIST.INACTIVE'
    );
  });

  it('lists the rules with their funnel and links each one', () => {
    const wrapper = mountRules({
      id: 5,
      rules: [
        { id: 7, name: 'Site', active: true, funnel_name: 'Vendas' },
        {
          id: 8,
          name: 'Todos os leads',
          active: true,
          any_lead_source: true,
          funnel_name: null,
        },
      ],
    });

    expect(wrapper.find('[data-notice="no-rule"]').exists()).toBe(false);
    const items = wrapper.findAll('li');
    expect(items).toHaveLength(2);
    expect(items[0].text()).toContain('Vendas');
    expect(items[1].text()).toContain('CRM_LEAD_SOURCES.RULES.ANY_SOURCE');
    expect(items[1].text()).toContain('CRM_LEAD_SOURCES.RULES.NO_FUNNEL');
    expect(items[0].findComponent(RouterLinkStub).props('to')).toEqual({
      name: ROUTES.LEAD_RULE,
      params: { accountId: 1, ruleId: 7 },
      query: {},
    });
  });

  it('points to the rule made from the old settings of the source', () => {
    const wrapper = mountRules({
      id: 5,
      converted_rule_id: 7,
      rules: [{ id: 7, name: 'Site', active: true, funnel_name: 'Vendas' }],
    });

    const notice = wrapper.find('[data-notice="converted"]');
    expect(notice.text()).toContain('CRM_LEAD_SOURCES.RULES.CONVERTED');
    expect(notice.findComponent(RouterLinkStub).text()).toBe('Site');
    expect(notice.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: ROUTES.LEAD_RULE,
      params: { ruleId: 7 },
    });
  });
});
