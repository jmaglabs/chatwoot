import { nextTick } from 'vue';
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

  describe('wide row columns', () => {
    const column = (wrapper, key) =>
      wrapper.get(`[data-card-column="${key}"]`).text();

    it('shows inbox, assignee, status with labels and time', () => {
      const wrapper = mountCard(
        {
          lastActivityAt: 1700000000,
          primaryActor: {
            id: 10,
            status: 'open',
            labels: ['vip'],
            meta: {
              sender: { name: 'Jane Doe' },
              assignee: { id: 3, name: 'Agente Exemplo' },
            },
          },
        },
        { accountLabels: [{ id: 1, title: 'vip', color: '#f00' }] }
      );

      expect(column(wrapper, 'inbox')).toBe('Support');
      expect(column(wrapper, 'assignee')).toBe('Agente Exemplo');
      expect(column(wrapper, 'status')).toContain('INBOX.CARD.STATUS.OPEN');
      expect(column(wrapper, 'status')).toContain('vip');
      expect(column(wrapper, 'time')).not.toBe('');
      // The stacked footer keeps leaving "open" out.
      expect(wrapper.get('.inbox-card-footer').text()).not.toContain(
        'INBOX.CARD.STATUS.OPEN'
      );
    });

    it('names the unread dot in the time column', () => {
      const unread = mountCard({ readAt: null });
      const dot = unread.get('[data-card-column="time"] [role="img"]');
      expect(dot.attributes('aria-label')).toBe('INBOX.CARD.UNREAD');

      const read = mountCard({ readAt: 1700000100 });
      expect(read.find('[data-card-column="time"] [role="img"]').exists()).toBe(
        false
      );
    });

    it('says when nobody is assigned', () => {
      const wrapper = mountCard();

      expect(column(wrapper, 'assignee')).toBe('INBOX.CARD.NO_ASSIGNEE');
      expect(wrapper.get('[data-card-info="assignee"]').text()).toBe(
        'INBOX.CARD.NO_ASSIGNEE'
      );
    });

    it('has no columns when the conversation is unavailable', () => {
      const wrapper = mountCard({ available: false, primaryActor: null });

      expect(wrapper.find('.inbox-card-columns').exists()).toBe(false);
      expect(wrapper.find('[data-card-info]').exists()).toBe(false);
    });
  });

  it('marks as read, unread, snoozes or deletes from the hover actions', async () => {
    const wrapper = mountCard();
    await wrapper.get('[data-action="mark_as_read"]').trigger('click');
    await wrapper.get('[data-action="snooze"]').trigger('click');
    await wrapper.get('[data-action="delete"]').trigger('click');

    expect(wrapper.emitted('markNotificationAsRead')).toHaveLength(1);
    expect(wrapper.emitted('snoozeNotification')[0][0].id).toBe(1);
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
      expect(await menuKeys(mountCard())).toEqual([
        'mark_as_read',
        'snooze',
        'delete',
      ]);
    });

    it('does not offer snooze on the card', () => {
      const wrapper = mountCard(unavailable);
      expect(wrapper.find('[data-action="snooze"]').exists()).toBe(false);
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

  describe('swipe on touch screens', () => {
    const BODY = '.inbox-card-body';
    const ACTIONS = '.inbox-card-swipe-actions';

    // jsdom has no PointerEvent: a plain event carries the pointer fields.
    const fire = async (element, type, fields) => {
      const event = new Event(type, { bubbles: true });
      Object.assign(event, fields);
      element.dispatchEvent(event);
      await nextTick();
    };

    const drag = async (wrapper, { dx, dy = 0, pointerType = 'touch' }) => {
      const body = wrapper.get(BODY).element;
      const at = (x, y) => ({
        pointerId: 1,
        pointerType,
        clientX: 300 + x,
        clientY: 50 + y,
      });
      await fire(body, 'pointerdown', at(0, 0));
      await fire(body, 'pointermove', at(dx / 2, dy / 2));
      await fire(body, 'pointermove', at(dx, dy));
      await fire(body, 'pointerup', at(dx, dy));
    };

    it('reveals read, snooze and delete behind the card when dragged to the left', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -120 });

      expect(wrapper.attributes('data-swipe-open')).toBe('true');
      expect(wrapper.get(BODY).attributes('style')).toContain(
        'translateX(-216px)'
      );
      const actions = wrapper.findAll(`${ACTIONS} button`);
      expect(actions.map(b => b.attributes('data-swipe-action'))).toEqual([
        'mark_as_read',
        'snooze',
        'delete',
      ]);
    });

    it('does not open the conversation at the end of the drag', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -120 });
      await wrapper.trigger('click');

      expect(wrapper.emitted('click')).toBeUndefined();
    });

    it('runs the action and closes the swipe', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -120 });
      await wrapper.get('[data-swipe-action="delete"]').trigger('click');

      expect(wrapper.emitted('deleteNotification')[0][0].id).toBe(1);
      expect(wrapper.find(ACTIONS).exists()).toBe(false);
    });

    it('snoozes from the swipe and closes it', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -120 });
      await wrapper.get('[data-swipe-action="snooze"]').trigger('click');

      expect(wrapper.emitted('snoozeNotification')[0][0].id).toBe(1);
      expect(wrapper.find(ACTIONS).exists()).toBe(false);
    });

    it('offers mark as unread for a read notification', async () => {
      const wrapper = mountCard({ readAt: 1700000000 });
      await drag(wrapper, { dx: -120 });
      await wrapper
        .get('[data-swipe-action="mark_as_unread"]')
        .trigger('click');

      expect(wrapper.emitted('markNotificationAsUnRead')).toHaveLength(1);
    });

    it('snaps back on a short drag and closes on a tap', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -30 });
      expect(wrapper.attributes('data-swipe-open')).toBe('false');

      await drag(wrapper, { dx: -120 });
      await wrapper.trigger('click');
      await wrapper.trigger('click');
      expect(wrapper.attributes('data-swipe-open')).toBe('false');
      expect(wrapper.emitted('click')).toBeUndefined();
    });

    it('closes when dragged back to the right', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -120 });
      await drag(wrapper, { dx: 120 });

      expect(wrapper.attributes('data-swipe-open')).toBe('false');
    });

    it('leaves vertical moves to the page scroll', async () => {
      const wrapper = mountCard();
      await drag(wrapper, { dx: -20, dy: 80 });

      expect(wrapper.attributes('data-swipe-open')).toBe('false');
      expect(wrapper.get(BODY).classes()).toContain('touch-pan-y');
    });

    it('ignores the mouse and selection mode', async () => {
      const mouse = mountCard();
      await drag(mouse, { dx: -120, pointerType: 'mouse' });
      expect(mouse.attributes('data-swipe-open')).toBe('false');

      const selecting = mountCard({}, { selectionMode: true });
      await drag(selecting, { dx: -120 });
      expect(selecting.attributes('data-swipe-open')).toBe('false');
    });

    it('offers only delete when the conversation is unavailable', async () => {
      const wrapper = mountCard({ primaryActor: null });
      await drag(wrapper, { dx: -120 });

      const actions = wrapper.findAll(`${ACTIONS} button`);
      expect(actions.map(b => b.attributes('data-swipe-action'))).toEqual([
        'delete',
      ]);
      expect(wrapper.get(BODY).attributes('style')).toContain(
        'translateX(-72px)'
      );
    });
  });
});
