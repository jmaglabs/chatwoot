import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import ConversationSwipeRow from '../ConversationSwipeRow.vue';
import { openSwipeRowId, closeSwipeRows } from '../swipeRowState';

const ROW_WIDTH = 375;

const mountRow = (props = {}) => {
  const onCardClick = vi.fn();
  const wrapper = mount(ConversationSwipeRow, {
    props: { rowId: 1, enabled: true, ...props },
    slots: {
      default: {
        template: '<div class="conversation" @click="onClick">card</div>',
        setup: () => ({ onClick: onCardClick }),
      },
    },
    global: {
      mocks: { $t: key => key },
      stubs: { Icon: true },
    },
    attachTo: document.body,
  });
  Object.defineProperty(wrapper.element, 'offsetWidth', {
    configurable: true,
    value: ROW_WIDTH,
  });
  return { wrapper, onCardClick };
};

// jsdom has no PointerEvent, so build one with the fields the row reads.
const pointer = async (wrapper, type, x, y = 100, extra = {}) => {
  const event = new Event(type, { bubbles: true, cancelable: true });
  Object.entries({
    pointerId: 1,
    pointerType: 'touch',
    isPrimary: true,
    clientX: x,
    clientY: y,
    ...extra,
  }).forEach(([key, value]) => {
    Object.defineProperty(event, key, { value });
  });
  wrapper.element.dispatchEvent(event);
  await nextTick();
};

const swipe = async (wrapper, fromX, toX, { y = 100, endY = y } = {}) => {
  await pointer(wrapper, 'pointerdown', fromX, y);
  const steps = 5;
  for (let i = 1; i <= steps; i += 1) {
    const x = fromX + ((toX - fromX) * i) / steps;
    const currentY = y + ((endY - y) * i) / steps;
    // eslint-disable-next-line no-await-in-loop
    await pointer(wrapper, 'pointermove', x, currentY);
  }
  await pointer(wrapper, 'pointerup', toX, endY);
};

const actions = wrapper =>
  wrapper
    .findAll('[data-swipe-action]')
    .map(b => b.attributes('data-swipe-action'));

describe('ConversationSwipeRow', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    closeSwipeRows();
  });

  afterEach(() => {
    vi.useRealTimers();
    document.body.innerHTML = '';
  });

  it('shows More, Delete and Resolve when swiped left by an admin', async () => {
    const { wrapper } = mountRow({ canDelete: true });
    await swipe(wrapper, 300, 120);

    expect(actions(wrapper)).toEqual(['more', 'delete', 'toggle-status']);
    expect(wrapper.vm.offset).toBe(-216);
    expect(openSwipeRowId.value).toBe(1);
    expect(wrapper.text()).toContain('CONVERSATION.SWIPE_ACTIONS.RESOLVE');
  });

  it('hides Delete for people who cannot delete and offers Reopen when resolved', async () => {
    const { wrapper } = mountRow({ canDelete: false, isResolved: true });
    await swipe(wrapper, 300, 150);

    expect(actions(wrapper)).toEqual(['more', 'toggle-status']);
    expect(wrapper.vm.offset).toBe(-144);
    expect(wrapper.text()).toContain('CONVERSATION.SWIPE_ACTIONS.REOPEN');
  });

  it('leaves only "More" to a role that cannot change the conversation', async () => {
    const { wrapper } = mountRow({ canDelete: false, canUpdate: false });
    await swipe(wrapper, 300, 200);

    expect(actions(wrapper)).toEqual(['more']);
    expect(wrapper.vm.offset).toBe(-72);
  });

  it('emits the action and closes the row when a button is tapped', async () => {
    const { wrapper } = mountRow({ canDelete: true });
    await swipe(wrapper, 300, 120);
    await wrapper.find('[data-swipe-action="delete"]').trigger('click');

    expect(wrapper.emitted('delete')).toHaveLength(1);
    expect(wrapper.vm.offset).toBe(0);

    await swipe(wrapper, 300, 120);
    await wrapper.find('[data-swipe-action="more"]').trigger('click');
    expect(wrapper.emitted('more')).toHaveLength(1);
    expect(wrapper.emitted('more')[0][0]).toHaveProperty('x');
  });

  it('shows Read or Unread on a short swipe right and runs it on a long one', async () => {
    const { wrapper } = mountRow({ hasUnread: true });
    await swipe(wrapper, 100, 170);

    expect(actions(wrapper)).toEqual(['toggle-read']);
    expect(wrapper.text()).toContain('CONVERSATION.SWIPE_ACTIONS.MARK_AS_READ');
    expect(wrapper.emitted('toggleRead')).toBeUndefined();

    await wrapper.find('[data-swipe-action="toggle-read"]').trigger('click');
    expect(wrapper.emitted('toggleRead')).toHaveLength(1);

    await swipe(wrapper, 60, 320);
    expect(wrapper.emitted('toggleRead')).toHaveLength(2);
    expect(wrapper.vm.offset).toBe(0);
  });

  it('keeps vertical scrolling for the list', async () => {
    const { wrapper } = mountRow({ canDelete: true });
    await swipe(wrapper, 200, 190, { y: 100, endY: 260 });

    expect(wrapper.vm.offset).toBe(0);
    expect(actions(wrapper)).toEqual([]);
  });

  it('leaves a touch that starts at the left edge to the back gesture', async () => {
    const { wrapper } = mountRow();
    await swipe(wrapper, 8, 200);

    expect(wrapper.vm.offset).toBe(0);
    expect(wrapper.emitted('toggleRead')).toBeUndefined();
  });

  it('ignores the mouse, so nothing changes on a computer', async () => {
    const { wrapper } = mountRow({ canDelete: true });
    await pointer(wrapper, 'pointerdown', 300, 100, { pointerType: 'mouse' });
    await pointer(wrapper, 'pointermove', 100, 100, { pointerType: 'mouse' });
    await pointer(wrapper, 'pointerup', 100, 100, { pointerType: 'mouse' });

    expect(wrapper.vm.offset).toBe(0);
  });

  it('does nothing when disabled', async () => {
    const { wrapper } = mountRow({ enabled: false });
    await swipe(wrapper, 300, 100);

    expect(wrapper.vm.offset).toBe(0);
    expect(wrapper.classes()).not.toContain('swipe-row--enabled');
  });

  it('closes the open row on a tap instead of opening the conversation', async () => {
    const { wrapper, onCardClick } = mountRow();
    await swipe(wrapper, 300, 120);
    vi.advanceTimersByTime(500);
    await wrapper.find('.conversation').trigger('click');

    expect(onCardClick).not.toHaveBeenCalled();
    expect(wrapper.vm.offset).toBe(0);

    await wrapper.find('.conversation').trigger('click');
    expect(onCardClick).toHaveBeenCalledTimes(1);
  });

  it('keeps only one row open at a time', async () => {
    const { wrapper } = mountRow();
    await swipe(wrapper, 300, 120);
    expect(wrapper.vm.offset).toBeLessThan(0);

    openSwipeRowId.value = 2;
    await nextTick();
    expect(wrapper.vm.offset).toBe(0);
  });

  it('closes when the person touches outside the row', async () => {
    const { wrapper } = mountRow();
    await swipe(wrapper, 300, 120);

    document.body.dispatchEvent(new Event('pointerdown', { bubbles: true }));
    await nextTick();
    expect(wrapper.vm.offset).toBe(0);
  });

  it('opens the actions menu on a long press without opening the conversation', async () => {
    const { wrapper, onCardClick } = mountRow();
    await pointer(wrapper, 'pointerdown', 200, 100);
    vi.advanceTimersByTime(600);
    await pointer(wrapper, 'pointerup', 200, 100);
    await wrapper.find('.conversation').trigger('click');

    expect(wrapper.emitted('longPress')).toEqual([[{ x: 200, y: 100 }]]);
    expect(onCardClick).not.toHaveBeenCalled();
  });

  it('does not treat a quick tap as a long press', async () => {
    const { wrapper, onCardClick } = mountRow();
    await pointer(wrapper, 'pointerdown', 200, 100);
    vi.advanceTimersByTime(150);
    await pointer(wrapper, 'pointerup', 200, 100);
    vi.advanceTimersByTime(600);
    await wrapper.find('.conversation').trigger('click');

    expect(wrapper.emitted('longPress')).toBeUndefined();
    expect(onCardClick).toHaveBeenCalledTimes(1);
  });
});
