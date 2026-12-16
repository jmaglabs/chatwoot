import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmLeadRulesAPI from 'dashboard/api/crmLeadRules';
import LeadRuleExistingContacts from './LeadRuleExistingContacts.vue';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmLeadRules', () => ({
  default: { countExistingContacts: vi.fn(), markExistingContacts: vi.fn() },
}));

withFullI18n();

const RULE = { id: 5, condition_type: 'label', incomplete: false };

const open = vi.fn();
const DialogStub = {
  name: 'Dialog',
  props: ['title'],
  emits: ['confirm'],
  methods: { open, close: vi.fn() },
  template: '<div />',
};

const mountSection = (rule = RULE) =>
  mount(LeadRuleExistingContacts, {
    props: { rule },
    global: { stubs: { Dialog: DialogStub } },
  });

const button = (wrapper, text) =>
  wrapper.findAll('section > div button').find(item => item.text() === text);

const preview = async wrapper => {
  await button(wrapper, 'See how many fit').trigger('click');
  await flushPromises();
};

describe('LeadRuleExistingContacts', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('marks the old contacts only after the preview and the confirmation', async () => {
    CrmLeadRulesAPI.countExistingContacts.mockResolvedValue({
      data: { count: 12 },
    });
    CrmLeadRulesAPI.markExistingContacts.mockResolvedValue({});
    const wrapper = mountSection();
    expect(button(wrapper, 'Mark as leads')).toBeUndefined();

    await preview(wrapper);
    expect(CrmLeadRulesAPI.countExistingContacts).toHaveBeenCalledWith(5);
    expect(wrapper.get('[data-testid="lead-rule-count"]').text()).toBe(
      '12 old contacts would be marked as leads.'
    );

    await button(wrapper, 'Mark as leads').trigger('click');
    expect(open).toHaveBeenCalled();
    expect(CrmLeadRulesAPI.markExistingContacts).not.toHaveBeenCalled();

    const dialog = wrapper.findComponent({ name: 'Dialog' });
    expect(dialog.props('title')).toBe('Mark 12 contacts as leads?');
    dialog.vm.$emit('confirm');
    await flushPromises();

    expect(CrmLeadRulesAPI.markExistingContacts).toHaveBeenCalledWith(5);
    expect(alert).toHaveBeenCalledWith(
      'Marking started. The contacts will show up in Leads shortly.'
    );
    expect(wrapper.find('[data-testid="lead-rule-count"]').exists()).toBe(
      false
    );
  });

  it('offers nothing to mark when no contact fits', async () => {
    CrmLeadRulesAPI.countExistingContacts.mockResolvedValue({
      data: { count: 0 },
    });
    const wrapper = mountSection();
    await preview(wrapper);

    expect(wrapper.get('[data-testid="lead-rule-count"]').text()).toBe(
      'No old contact fits this rule.'
    );
    expect(button(wrapper, 'Mark as leads')).toBeUndefined();
  });

  it('forgets the count when the rule is saved again', async () => {
    CrmLeadRulesAPI.countExistingContacts.mockResolvedValue({
      data: { count: 3 },
    });
    const wrapper = mountSection();
    await preview(wrapper);

    await wrapper.setProps({ rule: { ...RULE, label_id: 8 } });

    expect(wrapper.find('[data-testid="lead-rule-count"]').exists()).toBe(
      false
    );
  });

  it('explains the limit of old ads and blocks an incomplete rule', () => {
    expect(
      mountSection({ ...RULE, condition_type: 'whatsapp_ad' }).text()
    ).toContain('On WAHA inboxes');
    expect(
      button(
        mountSection({ ...RULE, incomplete: true }),
        'See how many fit'
      ).attributes('disabled')
    ).toBeDefined();
  });
});
