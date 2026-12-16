import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import SupportCasesAPI from 'dashboard/api/supportCases';
import SupportCaseDetails from './SupportCaseDetails.vue';

vi.mock('dashboard/api/supportCases', () => ({
  default: { show: vi.fn(), resolve: vi.fn() },
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({}),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    route: { params: { caseId: '23' }, query: {}, fullPath: '/crm/cases/23' },
    accountScopedRoute: (name, params) => ({ name, params }),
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
