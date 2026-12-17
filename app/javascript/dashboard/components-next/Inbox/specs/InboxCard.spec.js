import { shallowMount } from '@vue/test-utils';
import InboxCard from '../InboxCard.vue';
import InboxContextMenu from 'dashboard/routes/dashboard/inbox/components/InboxContextMenu.vue';

// Fictional data only.
const UNREAD_DOT = '.unread-dot';
const TITLE = '.inbox-card-title';
const PREVIEW = '.inbox-card-preview';
const SUBJECT = '.inbox-card-subject';
const SENDER_NAME = `${PREVIEW} .font-medium`;
const BADGE = '.reason-badge';

const mountCard = (inboxItem = {}, props = {}) =>
  shallowMount(InboxCard, {
    props: {
      inboxItem: {
        id: 1,
        readAt: null,
        notificationType: 'assigned_conversation_new_message',
        pushMessageBody: 'Jane Doe: Hello there',
        primaryActor: {
          id: 10,
          channel: 'Channel::WebWidget',
          meta: { sender: { name: 'Jane Doe' } },
          labels: [],
        },
        ...inboxItem,
      },
      stateInbox: { name: 'Support', channelType: 'Channel::WebWidget' },
      ...props,
    },
  });

const previewText = wrapper => wrapper.get(PREVIEW).text();

describe('InboxCard', () => {
  it('shows the contact name once, without repeating it in the preview', () => {
    const wrapper = mountCard();

    expect(wrapper.get(TITLE).text()).toBe('Jane Doe');
    expect(wrapper.find(SENDER_NAME).exists()).toBe(false);
    expect(previewText(wrapper)).toBe('Hello there');
  });

  it('shows another sender, such as an agent, in bold', () => {
    const wrapper = mountCard({
      pushMessageBody: 'Agente Exemplo: Já respondi',
    });

    expect(wrapper.get(SENDER_NAME).text()).toBe('Agente Exemplo:');
    expect(previewText(wrapper)).toBe('Agente Exemplo: Já respondi');
  });

  it('shows the unread dot only for unread notifications', () => {
    expect(mountCard().find(UNREAD_DOT).exists()).toBe(true);
    expect(mountCard({ readAt: 1700000000 }).find(UNREAD_DOT).exists()).toBe(
      false
    );
  });

  it('drops the leading separator when there is no sender name', () => {
    const wrapper = mountCard({ pushMessageBody: ': Hello there' });

    expect(wrapper.find(SENDER_NAME).exists()).toBe(false);
    expect(previewText(wrapper)).toBe('Hello there');
  });

  it('emphasises only the text before the first colon', () => {
    const wrapper = mountCard({ pushMessageBody: 'John Roe: Meet at 10:30' });

    expect(wrapper.get(SENDER_NAME).text()).toBe('John Roe:');
    expect(previewText(wrapper)).toBe('John Roe: Meet at 10:30');
  });

  it('shows markup in the sender name and message as text', () => {
    const name = 'Jane <img src="x">';
    const message = '<form><input name="field"></form><b>Hello</b>';
    const wrapper = mountCard({ pushMessageBody: `${name}: ${message}` });

    expect(wrapper.find('form').exists()).toBe(false);
    expect(wrapper.find('input').exists()).toBe(false);
    expect(wrapper.find('img').exists()).toBe(false);
    expect(wrapper.find('b').exists()).toBe(false);
    expect(previewText(wrapper)).toBe(`${name}: ${message}`);
  });

  it('shows the subject of emails', () => {
    const wrapper = mountCard({
      primaryActor: {
        id: 11,
        channel: 'Channel::Email',
        additionalAttributes: { mailSubject: 'Orçamento de exemplo' },
        meta: { sender: { name: 'Cliente Fictício' } },
      },
    });

    expect(wrapper.get(SUBJECT).text()).toBe('Orçamento de exemplo');
    expect(mountCard().find(SUBJECT).exists()).toBe(false);
  });

  it('shows a reason badge only when it adds information', () => {
    expect(mountCard().find(BADGE).exists()).toBe(false);
    expect(
      mountCard({ notificationType: 'conversation_assignment' })
        .find(BADGE)
        .exists()
    ).toBe(false);
    expect(
      mountCard({ notificationType: 'conversation_mention' }).get(BADGE).text()
    ).toBe('INBOX.REASON_BADGE.MENTION');
    expect(mountCard({ aiHandoff: true }).get(BADGE).text()).toBe(
      'INBOX.REASON_BADGE.AI_HANDOFF'
    );
  });

  it('shows up to two labels and the status when not open', () => {
    const wrapper = mountCard(
      {
        primaryActor: {
          id: 10,
          status: 'resolved',
          labels: ['vip', 'suporte', 'financeiro'],
          meta: { sender: { name: 'Jane Doe' } },
        },
      },
      {
        accountLabels: [
          { id: 1, title: 'vip', color: '#f00' },
          { id: 2, title: 'suporte', color: '#0f0' },
          { id: 3, title: 'financeiro', color: '#00f' },
        ],
      }
    );

    const text = wrapper.text();
    expect(text).toContain('vip');
    expect(text).toContain('suporte');
    expect(text).not.toContain('financeiro');
    expect(text).toContain('INBOX.CARD.MORE_LABELS');
    expect(text).toContain('INBOX.CARD.STATUS.RESOLVED');
  });

  it('marks as read, unread or deletes from the hover actions', async () => {
    const wrapper = mountCard();
    await wrapper.get('[data-action="mark_as_read"]').trigger('click');
    await wrapper.get('[data-action="delete"]').trigger('click');

    expect(wrapper.emitted('markNotificationAsRead')).toHaveLength(1);
    expect(wrapper.emitted('deleteNotification')).toHaveLength(1);
    expect(wrapper.emitted('click')).toBeUndefined();

    const read = mountCard({ readAt: 1700000000 });
    await read.get('[data-action="mark_as_unread"]').trigger('click');
    expect(read.emitted('markNotificationAsUnRead')).toHaveLength(1);
  });

  describe('when the conversation is no longer available', () => {
    const unavailable = { available: false, primaryActor: undefined };
    const menuKeys = async wrapper => {
      await wrapper.trigger('contextmenu');
      return wrapper
        .findComponent(InboxContextMenu)
        .props('menuItems')
        .map(item => item.key);
    };

    it('shows a neutral title instead of the notification body', () => {
      const wrapper = mountCard(unavailable);

      expect(wrapper.get(TITLE).text()).toBe(
        'INBOX.LIST.CONVERSATION_UNAVAILABLE'
      );
      expect(wrapper.find(PREVIEW).exists()).toBe(false);
    });

    it('does not open the conversation on click', async () => {
      const wrapper = mountCard(unavailable);
      await wrapper.trigger('click');

      expect(wrapper.emitted('click')).toBeUndefined();
    });

    it('opens the conversation on click when it is available', async () => {
      const wrapper = mountCard();
      await wrapper.trigger('click');

      expect(wrapper.emitted('click')).toHaveLength(1);
    });

    it('only offers delete in the context menu', async () => {
      expect(await menuKeys(mountCard(unavailable))).toEqual(['delete']);
      expect(await menuKeys(mountCard())).toEqual(['mark_as_read', 'delete']);
    });
  });

  describe('selection', () => {
    const CHECKBOX = '.inbox-card-select checkbox-stub';

    it('emits toggleSelect from the checkbox', async () => {
      const wrapper = mountCard({}, { selectionMode: true });
      await wrapper.get(CHECKBOX).trigger('change');

      expect(wrapper.emitted('toggleSelect')[0][0].id).toBe(1);
      expect(wrapper.emitted('click')).toBeUndefined();
    });

    it('selects instead of opening on click while selecting', async () => {
      const wrapper = mountCard({}, { selectionMode: true });
      await wrapper.trigger('click');

      expect(wrapper.emitted('toggleSelect')).toHaveLength(1);
      expect(wrapper.emitted('click')).toBeUndefined();
    });

    it('shows the checkbox on hover only outside selection mode', () => {
      expect(mountCard().get('.inbox-card-select').classes()).toContain(
        'hidden'
      );
      expect(
        mountCard({}, { selectionMode: true })
          .get('.inbox-card-select')
          .classes()
      ).toContain('flex');
    });

    it('highlights a selected card', () => {
      expect(mountCard({}, { isSelected: true }).classes()).toContain(
        'bg-n-brand/5'
      );
      expect(mountCard().classes()).not.toContain('bg-n-brand/5');
    });
  });
});
