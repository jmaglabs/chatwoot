import { onBeforeUnmount, onMounted } from 'vue';
import {
  deepActiveElement,
  hasOpenOverlay,
  isPlainEscape,
  isTypeableElement,
} from 'dashboard/helper/functionKeys';

/**
 * Escape leaves the open conversation (back to the list, the draft stays).
 * Whatever is open on top closes first: a window, a menu, the emoji picker,
 * the "/" quick replies, the enlarged reply box or a side panel. With the
 * cursor in the reply box (or any field) the first Escape only takes the
 * focus out of it, and the next one leaves.
 *
 * The page is read before any other handler runs (capture), because a menu
 * that closes on this same Escape is still on the page then; the conversation
 * is left only after all of them ran and none took the key.
 *
 * @param {Function} leave - goes back to the list.
 */
export function useEscapeToLeaveConversation(leave) {
  let canLeave = false;

  const beforeOthers = event => {
    canLeave =
      isPlainEscape(event) &&
      !event.repeat &&
      !isTypeableElement(deepActiveElement()) &&
      !hasOpenOverlay();
  };

  const afterOthers = event => {
    if (!isPlainEscape(event)) return;
    const shouldLeave = canLeave && !event.defaultPrevented;
    canLeave = false;
    if (shouldLeave) leave();
  };

  onMounted(() => {
    window.addEventListener('keydown', beforeOthers, true);
    window.addEventListener('keydown', afterOthers);
  });
  onBeforeUnmount(() => {
    window.removeEventListener('keydown', beforeOthers, true);
    window.removeEventListener('keydown', afterOthers);
  });
}
