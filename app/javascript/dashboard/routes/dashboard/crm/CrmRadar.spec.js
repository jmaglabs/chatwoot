import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmRadarAPI from 'dashboard/api/crmRadar';
import CrmRadar from './CrmRadar.vue';

vi.mock('dashboard/api/crmRadar', () => ({ default: { list: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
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
    expect(
      wrapper.findAllComponents(RouterLinkStub).map(link => link.props('to'))
    ).toContainEqual({
      name: 'crm_case_new',
      params: {},
      query: { conversation: 34 },
    });

    await wrapper.get('select').setValue('48');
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
