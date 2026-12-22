import {
  isActiveElementTypeable,
  isEscape,
} from 'shared/helpers/KeyboardHelpers';
import { createKeybindingsHandler } from 'tinykeys';
import { onUnmounted, onMounted } from 'vue';

/**
 * Tells if an Alt (Option) key press types a character instead of being a
 * shortcut: AltGr on Windows (Ctrl+Alt+A gives "á" on some layouts) and ⌥ on a
 * Mac (⌥ M gives "µ"). The typed character differs from the letter key.
 * @param {KeyboardEvent} e - The event object.
 * @returns {boolean} - True if the key press types a character.
 */
export const typesCharacter = e =>
  !!e.altKey &&
  !e.metaKey &&
  /^Key[A-Z]$/.test(e.code || '') &&
  typeof e.key === 'string' &&
  (e.key === 'Dead' ||
    (e.key.length === 1 &&
      e.key.toLowerCase() !== e.code.slice(3).toLowerCase()));

/**
 * Determines if the keyboard event should be ignored based on the element type and handler settings.
 * @param {Event} e - The event object.
 * @param {Object|Function} handler - The handler configuration or function.
 * @returns {boolean} - True if the event should be ignored, false otherwise.
 */
const shouldIgnoreEvent = (e, handler) => {
  const isTypeable = isActiveElementTypeable(e);
  const allowOnFocusedInput =
    typeof handler === 'function' ? false : handler.allowOnFocusedInput;

  if (isTypeable) {
    if (isEscape(e)) {
      e.target.blur();
    }
    // While typing, a key press that writes a character is not a shortcut.
    return !allowOnFocusedInput || typesCharacter(e);
  }
  return false;
};

/**
 * Wraps the event handler to include custom logic before executing the handler.
 * @param {Function} handler - The original event handler.
 * @returns {Function} - The wrapped handler.
 */
const keydownWrapper = handler => {
  return e => {
    if (shouldIgnoreEvent(e, handler)) return;
    //  extract the action to perform from the handler

    const actionToPerform =
      typeof handler === 'function' ? handler : handler.action;
    actionToPerform(e);
  };
};

/**
 * Wraps all provided keyboard events in handlers that skip key presses made
 * while typing (unless the handler allows it).
 * @param {Object} events - The object containing event names and their handlers.
 * @returns {Object} - The object with the same event names and wrapped handlers.
 */
function wrapEventsInKeybindingsHandler(events) {
  const wrappedEvents = {};
  Object.keys(events).forEach(eventName => {
    wrappedEvents[eventName] = keydownWrapper(events[eventName]);
  });
  return wrappedEvents;
}

/**
 * Vue composable to handle keyboard events with support for different keyboard layouts.
 * @param {Object} keyboardEvents - The keyboard events to handle.
 */
export async function useKeyboardEvents(keyboardEvents) {
  let abortController = new AbortController();

  onMounted(() => {
    if (!keyboardEvents) return;
    const wrappedEvents = wrapEventsInKeybindingsHandler(keyboardEvents);
    const keydownHandler = createKeybindingsHandler(wrappedEvents);

    document.addEventListener('keydown', keydownHandler, {
      signal: abortController.signal,
    });
  });

  onUnmounted(() => {
    abortController.abort();
  });
}
