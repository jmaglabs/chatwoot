import { defineComponent, h } from 'vue';
import { mount } from '@vue/test-utils';
import { useEscapeToLeaveConversation } from '../useEscapeToLeaveConversation';

const mountWith = leave =>
  mount(
    defineComponent({
      setup() {
        useEscapeToLeaveConversation(leave);
        return () => h('div');
      },
    }),
    { attachTo: document.body }
  );

const pressEscape = (target = document.body, init = {}) => {
  const event = new KeyboardEvent('keydown', {
    key: 'Escape',
    bubbles: true,
    cancelable: true,
    ...init,
  });
  target.dispatchEvent(event);
  return event;
};

describe('useEscapeToLeaveConversation', () => {
  let wrapper;
  let leave;
  beforeEach(() => {
    leave = vi.fn();
    wrapper = mountWith(leave);
  });
  afterEach(() => {
    wrapper.unmount();
    document.body.innerHTML = '';
  });

  it('leaves the conversation on Escape', () => {
    pressEscape();
    expect(leave).toHaveBeenCalledTimes(1);
  });

  it('ignores other keys, a modifier and a held key', () => {
    document.body.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })
    );
    pressEscape(document.body, { shiftKey: true });
    pressEscape(document.body, { repeat: true });
    pressEscape(document.body, { isComposing: true });
    expect(leave).not.toHaveBeenCalled();
  });

  it('only takes the cursor out of the reply box first', () => {
    document.body.insertAdjacentHTML('beforeend', '<textarea></textarea>');
    const field = document.querySelector('textarea');
    field.focus();
    // The page takes the focus out on this Escape (useKeyboardEvents)
    field.addEventListener('keydown', () => field.blur());
    pressEscape(field);
    expect(leave).not.toHaveBeenCalled();
    pressEscape();
    expect(leave).toHaveBeenCalledTimes(1);
  });

  it('closes what is open on top first', () => {
    document.body.insertAdjacentHTML(
      'beforeend',
      '<div role="menu"><button>Item</button></div>'
    );
    const menu = document.querySelector('[role="menu"]');
    // The menu closes on this same Escape
    window.addEventListener('keydown', () => menu.remove(), { once: true });
    pressEscape();
    expect(leave).not.toHaveBeenCalled();
    pressEscape();
    expect(leave).toHaveBeenCalledTimes(1);
  });

  it('stays when another part of the page took the Escape', () => {
    document.body.insertAdjacentHTML('beforeend', '<button>Item</button>');
    const button = document.querySelector('button');
    button.addEventListener('keydown', event => event.preventDefault());
    pressEscape(button);
    button.addEventListener('keydown', event => event.stopPropagation());
    pressEscape(button);
    expect(leave).not.toHaveBeenCalled();
  });
});
