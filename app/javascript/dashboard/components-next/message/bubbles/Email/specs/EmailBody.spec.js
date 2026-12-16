import { mount } from '@vue/test-utils';
import EmailBody from '../EmailBody.vue';

const html = '<p>Latest reply</p><div class="gmail_quote">Older reply</div>';

const mountBody = props =>
  mount(EmailBody, {
    props: { html, text: 'Latest reply', ...props },
    global: { stubs: { Icon: true } },
  });

describe('EmailBody', () => {
  it('hides the quoted history until the toggle is clicked', async () => {
    const wrapper = mountBody();

    expect(wrapper.find('.letter-render').text()).not.toContain('Older reply');

    const toggle = wrapper.find('button');
    expect(toggle.text()).toContain('CHAT_LIST.SHOW_QUOTED_TEXT');
    await toggle.trigger('click');

    expect(wrapper.find('.letter-render').text()).toContain('Older reply');
    expect(wrapper.find('button').text()).toContain(
      'CHAT_LIST.HIDE_QUOTED_TEXT'
    );
  });

  it('shows forwarded emails in full without a toggle', () => {
    const wrapper = mountBody({ isForwarded: true });

    expect(wrapper.find('.letter-render').text()).toContain('Older reply');
    expect(wrapper.find('button').exists()).toBe(false);
  });
});
