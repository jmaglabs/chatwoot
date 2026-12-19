import { shallowMount } from '@vue/test-utils';
import AgentMessageBubble from '../AgentMessageBubble.vue';
import TranslatingContent from '../TranslatingContent.vue';

describe('AgentMessageBubble', () => {
  it('shows only the text of an old Dyte video call', () => {
    const wrapper = shallowMount(AgentMessageBubble, {
      props: {
        message: 'Ana iniciou uma reunião',
        contentType: 'integrations',
        messageType: 1,
        messageId: 1,
        messageContentAttributes: { type: 'dyte', data: { meeting_id: 'm1' } },
      },
      global: {
        stubs: { TranslatingContent },
        directives: {
          dompurifyHtml: (el, { value }) => {
            el.innerHTML = value;
          },
        },
        mocks: { $t: key => key },
      },
    });

    expect(wrapper.text()).toBe('Ana iniciou uma reunião');
    expect(wrapper.find('button').exists()).toBe(false);
  });
});
