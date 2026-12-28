import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import socialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialConnection from '../SocialConnection.vue';

vi.mock('dashboard/api/socialConnections', () => ({
  default: { get: vi.fn() },
}));

const facebook = { id: 5, channel_type: 'Channel::FacebookPage' };
const store = createStore({
  getters: { 'inboxes/getInbox': () => () => facebook },
});

const mountCard = async (connection, inbox = facebook) => {
  socialConnectionsAPI.get.mockResolvedValue({
    data: { payload: [{ id: 99, can_publish: true }, connection] },
  });
  const wrapper = mount(SocialConnection, {
    props: { inbox },
    global: {
      plugins: [store],
      stubs: { Reauthorize: { template: '<div><slot /></div>' } },
    },
  });
  const loading = wrapper.text();
  await flushPromises();
  return {
    wrapper,
    loading,
    use: key => wrapper.find(`[data-testid="social-use-${key}"]`).text(),
    reconnect: () => wrapper.find('[data-testid="reconnect"]'),
  };
};

const page = { id: 5, network: 'facebook', name: 'Facebook' };

describe('SocialConnection', () => {
  it('shows one connection for messages, comments and posts, and what is missing', async () => {
    const { wrapper, loading, use, reconnect } = await mountCard({
      ...page,
      can_comment: true,
      can_publish: false,
    });

    expect(loading).toContain('CHECKING');
    expect(wrapper.text()).toContain('TITLE_FACEBOOK');
    expect(use('messages')).toContain('.ALLOWED');
    expect(use('comments')).toContain('.ALLOWED');
    expect(use('posts')).toContain('NOT_ALLOWED');
    expect(reconnect().exists()).toBe(true);
  });

  it('asks for nothing when everything is allowed', async () => {
    const { wrapper, reconnect } = await mountCard(
      { id: 5, network: 'instagram', can_comment: true, can_publish: true },
      { id: 5, channel_type: 'Channel::Instagram' }
    );

    expect(wrapper.text()).toContain('TITLE_INSTAGRAM');
    expect(wrapper.text()).toContain('MESSAGES_INSTAGRAM');
    expect(reconnect().exists()).toBe(false);
  });

  it('does not guess when Meta did not say or the request failed', async () => {
    const unknown = await mountCard({
      ...page,
      can_comment: null,
      can_publish: null,
    });
    expect(unknown.use('comments')).toContain('UNKNOWN');
    expect(unknown.reconnect().exists()).toBe(false);

    socialConnectionsAPI.get.mockRejectedValue(new Error('offline'));
    const failed = mount(SocialConnection, {
      props: { inbox: facebook },
      global: { plugins: [store] },
    });
    await flushPromises();
    expect(failed.text()).toContain('UNKNOWN');
    expect(failed.text()).not.toContain('CHECKING');
  });

  it('leaves an expired login to the notice of the page', async () => {
    const { use, reconnect } = await mountCard(
      { ...page, can_comment: false, can_publish: false },
      { ...facebook, reauthorization_required: true }
    );
    expect(use('messages')).toContain('NOT_ALLOWED');
    expect(reconnect().exists()).toBe(false);
  });
});
