import { getCurrentInstance, onBeforeUnmount, onMounted } from 'vue';
import {
  areFunctionKeysEnabled,
  hasOpenOverlay,
} from 'dashboard/helper/functionKeys';

/**
 * Runs an action for an F key while the component that owns it is on the
 * page, so a key only acts where it makes sense (F4 needs an open
 * conversation, F9 the reply box). The key works with the cursor in the reply
 * box too: it types nothing. The browser's own use of the key (help, find)
 * is stopped; F5, F11 and F12 are never taken.
 *
 * @param {Object<string, Function>} keys - e.g. { F4: resolveOrReopen }.
 */
export function useFunctionKeys(keys) {
  // Read when the key is pressed: the part that owns the key needs nothing
  // more than the store it already has.
  const vm = getCurrentInstance();
  const uiSettings = () => vm?.proxy?.$store?.getters?.getUISettings;

  const onKeydown = event => {
    const action = keys[event.key];
    // Taken already: the same part of the page shown twice acts only once.
    if (!action || event.defaultPrevented) return;
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) {
      return;
    }
    if (!areFunctionKeysEnabled(uiSettings())) return;
    event.preventDefault();
    // Holding the key down does it once; a window or menu on top comes first.
    if (event.repeat || hasOpenOverlay()) return;
    action(event);
  };

  onMounted(() => document.addEventListener('keydown', onKeydown));
  onBeforeUnmount(() => document.removeEventListener('keydown', onKeydown));
}
