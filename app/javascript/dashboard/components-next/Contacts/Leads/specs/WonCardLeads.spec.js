import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmWonCardLeadsAPI from 'dashboard/api/crmWonCardLeads';
import WonCardLeads from '../WonCardLeads.vue';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmWonCardLeads', () => ({
  default: { count: vi.fn(), convert: vi.fn() },
}));
withFullI18n();

const open = vi.fn();
const DialogStub = {
  name: 'Dialog',
  props: ['title'],
  emits: ['confirm'],
  methods: { open, close: vi.fn() },
  template: '<div />',
};

describe('WonCardLeads', () => {
  beforeEach(() => vi.clearAllMocks());

  const preview = async count => {
    CrmWonCardLeadsAPI.count.mockResolvedValue({ data: { count } });
    const wrapper = mount(WonCardLeads, {
      global: {
        stubs: {
          Dialog: DialogStub,
          Policy: { template: '<div><slot /></div>' },
        },
      },
    });
    await wrapper.get('[data-testid="won-card-leads"]').trigger('click');
    await flushPromises();
    return wrapper;
  };

  it('converts only after showing how many leads there are', async () => {
    CrmWonCardLeadsAPI.convert.mockResolvedValue({});
    const wrapper = await preview(3);
    const dialog = wrapper.findComponent({ name: 'Dialog' });
    expect(open).toHaveBeenCalled();
    expect(dialog.props('title')).toBe('Turn 3 leads into customers?');
    expect(CrmWonCardLeadsAPI.convert).not.toHaveBeenCalled();

    dialog.vm.$emit('confirm');
    await flushPromises();
    expect(CrmWonCardLeadsAPI.convert).toHaveBeenCalledTimes(1);
  });

  it('says when no lead has a won card', async () => {
    await preview(0);
    expect(open).not.toHaveBeenCalled();
    expect(alert).toHaveBeenCalledWith('No open lead has a won card.');
  });
});
