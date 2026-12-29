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

  it('shows images that come inside the email only when allowed', () => {
    const source = 'data:image/png;base64,iVBORw0KGgo=';
    const image = { html: `<p>Logo</p><img src="${source}">` };

    expect(mountBody(image).html()).not.toContain(source);
    expect(
      mountBody({ ...image, allowInlineImages: true })
        .find('img')
        .attributes()
    ).toMatchObject({ src: source });
  });

  it('still drops scripts from emails with their own images', () => {
    const wrapper = mountBody({
      html: '<img src="data:image/png;base64,AA==" onerror="alert(1)"><script>alert(1)</script>',
      allowInlineImages: true,
    });

    expect(wrapper.html()).not.toContain('onerror');
    expect(wrapper.html()).not.toContain('<script');
  });
});
