import { onBeforeUnmount, ref, watch } from 'vue';
import { useEventListener } from '@vueuse/core';

const CLOSE_DELAY_MS = 250;
// On the way from an icon to the panel the mouse crosses other icons.
const SWITCH_DELAY_MS = 150;

// With the menu folded, the screens of an area float next to the rail while
// the mouse is over them. A menu teleported from the panel (the sort of a
// list) is outside of it, so the panel waits for that menu to close.
export function useAreaFlyout(isEnabled) {
  const flyoutName = ref(null);
  let timer = null;

  const later = (callback, delay) => {
    clearTimeout(timer);
    timer = setTimeout(callback, delay);
  };

  const closeFlyout = () => {
    clearTimeout(timer);
    flyoutName.value = null;
  };

  const openFlyout = name => {
    clearTimeout(timer);
    if (isEnabled.value) flyoutName.value = name;
  };

  const hoverArea = name => {
    if (!flyoutName.value) {
      openFlyout(name);
      return;
    }
    later(() => openFlyout(name), SWITCH_DELAY_MS);
  };

  const keepFlyout = () => clearTimeout(timer);

  const leaveFlyout = () => {
    if (!flyoutName.value) return;
    later(() => {
      if (document.querySelector('[data-popover-content]')) leaveFlyout();
      else closeFlyout();
    }, CLOSE_DELAY_MS);
  };

  watch(isEnabled, enabled => {
    if (!enabled) closeFlyout();
  });
  useEventListener(document, 'keydown', ({ key }) => {
    if (key === 'Escape') closeFlyout();
  });
  onBeforeUnmount(() => clearTimeout(timer));

  return {
    flyoutName,
    openFlyout,
    closeFlyout,
    hoverArea,
    keepFlyout,
    leaveFlyout,
  };
}
