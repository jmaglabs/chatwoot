import { mount } from '@vue/test-utils';
import GroupChatAiNotice from '../GroupChatAiNotice.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

describe('GroupChatAiNotice', () => {
  it('tells that the AI is off in the group', () => {
    const wrapper = mount(GroupChatAiNotice);
    const notice = wrapper.find('[data-testid="group-chat-ai-notice"]');

    expect(notice.exists()).toBe(true);
    expect(notice.attributes('role')).toBe('status');
    expect(notice.text()).toBe('CONVERSATION.GROUP_AI_OFF');
  });
});
