import { shallowMount } from '@vue/test-utils';
import { h, ref } from 'vue';
import { createStore } from 'vuex';
import ConversationBox from '../ConversationBox.vue';
import ConversationHeader from '../ConversationHeader.vue';

const pickTemplate = vi.fn();
const canPickTemplate = ref(false);

const MessagesView = {
  name: 'MessagesView',
  setup(_, { expose }) {
    expose({
      canPickTemplate,
      pickTemplate,
      replyWindowLink: 'https://example.com/rule',
    });
    return () => h('div');
  },
};

const mountBox = () =>
  shallowMount(ConversationBox, {
    global: {
      stubs: {
        MessagesView,
        'woot-tabs': { name: 'WootTabs', template: '<div><slot /></div>' },
        'woot-tabs-item': true,
      },
      plugins: [
        createStore({
          getters: {
            getSelectedChat: () => ({ id: 12, inbox_id: 3 }),
            'dashboardApps/getRecords': () => [
              { id: 1, title: 'App', content: [] },
            ],
          },
          actions: {
            'inboxAssignableAgents/fetch': () => {},
            'conversationLabels/get': () => {},
            'dashboardApps/get': () => {},
          },
        }),
      ],
      mocks: { $t: key => key },
    },
  });

describe('ConversationBox', () => {
  it('gives the window badge of the header what the reply box knows', async () => {
    const wrapper = mountBox();
    await wrapper.vm.$nextTick();
    const header = wrapper.findComponent(ConversationHeader);

    expect(header.props('canPickTemplate')).toBe(false);
    expect(header.props('windowPolicyLink')).toBe('https://example.com/rule');

    canPickTemplate.value = true;
    await wrapper.vm.$nextTick();
    expect(header.props('canPickTemplate')).toBe(true);
  });

  it('goes back to the messages to pick a template', async () => {
    const wrapper = mountBox();
    const tabs = wrapper.findComponent({ name: 'WootTabs' });
    await tabs.vm.$emit('change', 1);

    await wrapper.findComponent(ConversationHeader).vm.$emit('pickTemplate');
    await wrapper.vm.$nextTick();

    expect(wrapper.vm.activeIndex).toBe(0);
    expect(pickTemplate).toHaveBeenCalledTimes(1);
  });
});
