import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmRadarAPI from 'dashboard/api/crmRadar';
import CrmRadar from './CrmRadar.vue';

const reminderMocks = vi.hoisted(() => ({ open: vi.fn() }));

vi.mock('dashboard/api/crmRadar', () => ({ default: { list: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock(
  'dashboard/components-next/ConversationReminders/ReminderDialog.vue',
  () => ({
    default: {
      name: 'ReminderDialog',
      props: ['conversationId', 'inboxId'],
      template: '<div />',
      methods: { open: reminderMocks.open },
    },
  })
);

vi.mock('../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="meta" /><slot name="tabs" /><slot name="actions" /></header>',
  },
}));

withFullI18n();

describe('Response radar', () => {
  it('offers a case for a waiting contact and refreshes when the threshold changes', async () => {
    CrmRadarAPI.list
      .mockResolvedValueOnce({
        data: {
          payload: [
            {
              id: 34,
              contact_name: 'Cliente teste',
              inbox_id: 7,
              waiting_since: '2026-12-14T13:00:00Z',
            },
          ],
          next_page: null,
        },
      })
      .mockResolvedValueOnce({ data: { payload: [], next_page: null } });
    const wrapper = mount(CrmRadar, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Cliente teste');
    // Cases are opened by the AI agent only: no "open a case" here.
    expect(
      wrapper
        .findAllComponents(RouterLinkStub)
        .map(link => link.props('to').name)
    ).not.toContain('crm_case_new');

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Remind')
      .trigger('click');
    await flushPromises();
    const dialog = wrapper.findComponent({ name: 'ReminderDialog' });
    expect(dialog.props('conversationId')).toBe(34);
    expect(dialog.props('inboxId')).toBe(7);
    expect(reminderMocks.open).toHaveBeenCalled();

    await wrapper
      .findAll('button')
      .find(button => button.text() === '48 h')
      .trigger('click');
    await flushPromises();
    expect(CrmRadarAPI.list).toHaveBeenLastCalledWith(
      { hours: 48, page: 1 },
      expect.any(AbortSignal)
    );
    expect(wrapper.text()).toContain(
      'No conversations have reached this wait time.'
    );
    wrapper.unmount();
  });
});
