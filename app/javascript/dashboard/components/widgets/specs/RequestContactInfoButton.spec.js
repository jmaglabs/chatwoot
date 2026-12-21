import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import RequestContactInfoButton from '../RequestContactInfoButton.vue';

const { alert, dispatch } = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useInbox', async () => {
  const { ref } = await import('vue');
  return { useInbox: () => ({ isAWhatsAppCloudChannel: ref(true) }) };
});
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  const getters = {
    getSelectedChat: { id: 12, meta: { sender: { id: 3 } }, messages: [] },
    'contacts/getContact': () => ({ id: 3 }),
  };
  return {
    useStore: () => ({ dispatch }),
    useMapGetter: name => ref(getters[name]),
  };
});

withFullI18n();

describe('RequestContactInfoButton', () => {
  it.each([
    ['error', { data: { error: 'Pedido já enviado' } }],
    ['message', { status: 422, data: { message: 'Contato na blacklist' } }],
  ])('shows the server %s when the request fails', async (key, response) => {
    dispatch.mockImplementation(async action => {
      if (action === 'requestContactInfo')
        throw Object.assign(new Error(), { response });
      return { available: true };
    });
    const wrapper = mount(RequestContactInfoButton, {
      props: { asMenuItem: true },
    });
    await flushPromises();

    await wrapper.find('button').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenLastCalledWith(response.data[key]);
  });
});
