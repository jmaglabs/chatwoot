import { defineComponent, h, nextTick } from 'vue';
import { mount } from '@vue/test-utils';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import {
  useVisualViewportHeight,
  VIEWPORT_HEIGHT_VAR,
} from '../useVisualViewportHeight';

vi.mock('dashboard/composables/useNarrowTouchScreen', async () => {
  const { ref } = await import('vue');
  const narrow = ref(false);
  return { useNarrowTouchScreen: () => narrow };
});

const Host = defineComponent({
  setup() {
    useVisualViewportHeight();
    return () => h('div');
  },
});

const fakeViewport = height => {
  const listeners = {};
  return {
    height,
    addEventListener: vi.fn((name, fn) => {
      listeners[name] = fn;
    }),
    removeEventListener: vi.fn(name => {
      delete listeners[name];
    }),
    fire(name) {
      listeners[name]?.();
    },
    listeners,
  };
};

const cssVar = () =>
  document.documentElement.style.getPropertyValue(VIEWPORT_HEIGHT_VAR);

describe('useVisualViewportHeight', () => {
  const narrowTouch = useNarrowTouchScreen();
  const original = window.visualViewport;
  let viewport;

  beforeEach(() => {
    viewport = fakeViewport(640.4);
    Object.defineProperty(window, 'visualViewport', {
      configurable: true,
      value: viewport,
    });
  });

  afterEach(() => {
    narrowTouch.value = false;
    Object.defineProperty(window, 'visualViewport', {
      configurable: true,
      value: original,
    });
    document.documentElement.style.removeProperty(VIEWPORT_HEIGHT_VAR);
  });

  it('does nothing on a desktop', () => {
    const wrapper = mount(Host);

    expect(cssVar()).toBe('');
    expect(viewport.addEventListener).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('follows the visible height on a phone, keyboard included', () => {
    narrowTouch.value = true;
    const wrapper = mount(Host);
    expect(cssVar()).toBe('640px');

    viewport.height = 380;
    viewport.fire('resize');
    expect(cssVar()).toBe('380px');
    wrapper.unmount();
  });

  it('stops and clears the height when the screen turns wide', async () => {
    narrowTouch.value = true;
    const wrapper = mount(Host);

    narrowTouch.value = false;
    await nextTick();

    expect(cssVar()).toBe('');
    expect(viewport.listeners).toEqual({});
    wrapper.unmount();
  });

  it('clears the height when the app closes', () => {
    narrowTouch.value = true;
    const wrapper = mount(Host);

    wrapper.unmount();

    expect(cssVar()).toBe('');
    expect(viewport.listeners).toEqual({});
  });
});
