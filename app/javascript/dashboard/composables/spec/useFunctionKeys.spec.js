import { defineComponent, h, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { useFunctionKeys } from '../useFunctionKeys';

const uiSettings = ref({});
const $store = {
  get getters() {
    return { getUISettings: uiSettings.value };
  },
};

const mountWith = keys =>
  mount(
    defineComponent({
      setup() {
        useFunctionKeys(keys);
        return () => h('div');
      },
    }),
    { attachTo: document.body, global: { mocks: { $store } } }
  );

const press = (key, init = {}) => {
  const event = new KeyboardEvent('keydown', {
    key,
    bubbles: true,
    cancelable: true,
    ...init,
  });
  document.body.dispatchEvent(event);
  return event;
};

describe('useFunctionKeys', () => {
  let wrapper;
  afterEach(() => {
    wrapper?.unmount();
    uiSettings.value = {};
    document.body.innerHTML = '';
  });

  it('runs the action of the key and keeps the browser out of it', () => {
    const action = vi.fn();
    wrapper = mountWith({ F4: action });
    const event = press('F4');
    expect(action).toHaveBeenCalledTimes(1);
    expect(event.defaultPrevented).toBe(true);
  });

  it('leaves other keys and keys with a modifier alone', () => {
    const action = vi.fn();
    wrapper = mountWith({ F4: action });
    expect(press('F5').defaultPrevented).toBe(false);
    expect(press('F4', { ctrlKey: true }).defaultPrevented).toBe(false);
    expect(press('F4', { altKey: true }).defaultPrevented).toBe(false);
    expect(action).not.toHaveBeenCalled();
  });

  it('does nothing when the F keys are turned off', () => {
    const action = vi.fn();
    uiSettings.value = { function_keys_disabled: true };
    wrapper = mountWith({ F1: action });
    expect(press('F1').defaultPrevented).toBe(false);
    expect(action).not.toHaveBeenCalled();
  });

  it('waits while a window or menu is open, and on a held key', () => {
    const action = vi.fn();
    wrapper = mountWith({ F2: action });
    press('F2', { repeat: true });
    document.body.insertAdjacentHTML('beforeend', '<div role="dialog"></div>');
    expect(press('F2').defaultPrevented).toBe(true);
    expect(action).not.toHaveBeenCalled();
  });

  it('acts once when the same part is on the page twice', () => {
    const first = vi.fn();
    const second = vi.fn();
    wrapper = mountWith({ F10: first });
    const other = mountWith({ F10: second });
    press('F10');
    expect(first.mock.calls.length + second.mock.calls.length).toBe(1);
    other.unmount();
  });

  it('stops listening when the part leaves the page', () => {
    const action = vi.fn();
    wrapper = mountWith({ F4: action });
    wrapper.unmount();
    wrapper = null;
    press('F4');
    expect(action).not.toHaveBeenCalled();
  });
});
