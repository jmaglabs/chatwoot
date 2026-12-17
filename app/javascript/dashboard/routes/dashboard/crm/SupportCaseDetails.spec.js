import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import SupportCasesAPI from 'dashboard/api/supportCases';
import SupportCaseDetails from './SupportCaseDetails.vue';

const dispatch = vi.hoisted(() => vi.fn());

vi.mock('dashboard/api/supportCases', () => ({
  default: { show: vi.fn(), resolve: vi.fn(), acknowledge: vi.fn() },
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({}),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    route: { params: { caseId: '23' }, query: {}, fullPath: '/crm/cases/23' },
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

vi.mock('../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="meta" /><slot name="tabs" /><slot name="actions" /></header>',
  },
}));

withFullI18n();

const mountDetails = async () => {
  const wrapper = mount(SupportCaseDetails, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

describe('Case details in the alerts center', () => {
  afterEach(() => vi.clearAllMocks());

  it('lets a person take a new case, with no way to open one by hand', async () => {
    const item = {
      id: 23,
      title: 'Trocar produto',
      details: 'Cliente quer trocar o tamanho',
      conversation_id: 54,
      status: 'open',
      pilot_origin: false,
    };
    SupportCasesAPI.show.mockResolvedValue({ data: item });
    SupportCasesAPI.acknowledge.mockResolvedValue({
      data: { ...item, status: 'acknowledged', acknowledged_by_name: 'Ana' },
    });
    const wrapper = await mountDetails();

    expect(wrapper.text()).toContain('Case opened by the AI');
    expect(wrapper.text()).toContain('Not taken yet');
    expect(wrapper.text()).not.toContain('Open a case');

    await wrapper.get('[data-testid="case-take"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.acknowledge).toHaveBeenCalledWith('23');
    expect(dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.text()).toContain('Taken by Ana');
    expect(wrapper.find('[data-testid="case-take"]').exists()).toBe(false);
    expect(wrapper.find('form').exists()).toBe(true);
    wrapper.unmount();
  });

  it('goes back to the alerts filtered by cases', async () => {
    SupportCasesAPI.show.mockResolvedValue({
      data: { id: 23, title: 'X', conversation_id: 54, status: 'open' },
    });
    const wrapper = await mountDetails();

    const targets = wrapper
      .findAllComponents(RouterLinkStub)
      .map(link => link.props('to'));
    expect(targets).toContainEqual({
      name: 'crm_alerts',
      params: {},
      query: { type: 'case' },
    });
    wrapper.unmount();
  });
});

describe('Pilot case details', () => {
  it('labels the pilot reply and shows the recorded answer after resolving', async () => {
    const item = {
      id: 23,
      title: 'Check delivery',
      details: 'Confirm the shipping status',
      conversation_id: 54,
      pilot_origin: true,
    };
    SupportCasesAPI.show.mockResolvedValue({ data: item });
    SupportCasesAPI.resolve.mockResolvedValue({
      data: {
        ...item,
        resolved_at: '2026-12-15T15:00:00Z',
        resolution: 'We confirmed your delivery.',
      },
    });
    const wrapper = mount(SupportCaseDetails, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Resolve and reply to the test contact');
    await wrapper.get('textarea').setValue('We confirmed your delivery.');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(SupportCasesAPI.resolve).toHaveBeenCalledWith(
      '23',
      'We confirmed your delivery.'
    );
    expect(wrapper.text()).toContain('We confirmed your delivery.');
    expect(wrapper.find('form').exists()).toBe(false);
    wrapper.unmount();
  });
});
