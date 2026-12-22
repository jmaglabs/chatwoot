import { mount } from '@vue/test-utils';
import InboxSelector from '../InboxSelector.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const targetInbox = {
  name: 'Support',
  email: 'support@example.com',
  channelType: INBOX_TYPES.EMAIL,
};

const mountSelector = (props = {}) =>
  mount(InboxSelector, {
    props: { targetInbox, showInboxesDropdown: false, ...props },
  });

describe('InboxSelector', () => {
  it('shows the selected inbox with a remove button by default', async () => {
    const wrapper = mountSelector();

    expect(wrapper.text()).toContain('Support (support@example.com)');
    await wrapper.findComponent(Button).trigger('click');
    expect(wrapper.emitted('updateInbox')).toEqual([[null]]);
  });

  it('hides the remove button when the inbox is not removable', () => {
    const wrapper = mountSelector({ removable: false });

    expect(wrapper.text()).toContain('Support (support@example.com)');
    expect(wrapper.findComponent(Button).exists()).toBe(false);
  });

  // 320 px: a long inbox name or e-mail wraps instead of being cut.
  it('shows the whole selected inbox label on narrow screens', () => {
    const wrapper = mountSelector({
      targetInbox: {
        ...targetInbox,
        email: 'atendimento.filial.exemplo.sul@suporte-exemplo.com.br',
      },
    });
    const label = wrapper.find('span.text-sm');

    expect(label.text()).toContain(
      'atendimento.filial.exemplo.sul@suporte-exemplo.com.br'
    );
    expect(label.classes()).not.toContain('truncate');
    expect(label.classes()).toContain('[overflow-wrap:anywhere]');
  });

  it('opens an inbox list that fits the screen and wraps long labels', () => {
    const wrapper = mountSelector({
      targetInbox: null,
      selectedContact: { id: 1 },
      showInboxesDropdown: true,
      contactableInboxesList: [
        { label: 'Support (support@example.com)', action: 'inbox', value: 1 },
      ],
    });
    const menu = wrapper.findComponent({ name: 'DropdownMenu' });

    expect(menu.props('wrapLabels')).toBe(true);
    expect(menu.classes()).toContain('max-w-[min(24rem,calc(100%-2rem))]');
    expect(menu.classes()).not.toContain('max-w-sm');
  });
});
