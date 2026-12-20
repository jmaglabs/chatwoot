import { onBeforeUnmount, watch } from 'vue';
import { useNarrowTouchScreen } from './useNarrowTouchScreen';

export const VIEWPORT_HEIGHT_VAR = '--app-viewport-height';

// Phones: the app takes the height that is really visible (without Safari's
// bars and without the keyboard), so the reply box stays right above the
// keyboard. iOS scrolls the page up to show the focused field; as the app
// already fits, the page goes back to the top. Desktop keeps 100vh.
export function useVisualViewportHeight() {
  const isNarrowTouchScreen = useNarrowTouchScreen();
  const root = document.documentElement;
  let listening = false;

  const update = () => {
    const viewport = window.visualViewport;
    if (!viewport) return;
    root.style.setProperty(
      VIEWPORT_HEIGHT_VAR,
      `${Math.round(viewport.height)}px`
    );
    if (window.scrollY !== 0) window.scrollTo(0, 0);
  };

  const start = () => {
    const viewport = window.visualViewport;
    if (listening || !viewport) return;
    viewport.addEventListener('resize', update);
    viewport.addEventListener('scroll', update);
    listening = true;
    update();
  };

  const stop = () => {
    const viewport = window.visualViewport;
    if (listening && viewport) {
      viewport.removeEventListener('resize', update);
      viewport.removeEventListener('scroll', update);
    }
    listening = false;
    root.style.removeProperty(VIEWPORT_HEIGHT_VAR);
  };

  watch(isNarrowTouchScreen, isOn => (isOn ? start() : stop()), {
    immediate: true,
  });
  onBeforeUnmount(stop);

  return { isNarrowTouchScreen };
}
