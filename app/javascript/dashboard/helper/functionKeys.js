// Function keys (F1 to F10) for the people who answer conversations, and the
// checks shared with "Escape leaves the conversation".
//
// F5 (reload), F11 (full screen) and F12 (developer tools) stay with the
// browser. On a Mac the F keys may need the fn key.
export const FUNCTION_KEYS = Object.freeze({
  SHORTCUTS: 'F1',
  ASSIGN_TO_ME: 'F2',
  SEARCH: 'F3',
  RESOLVE_OR_REOPEN: 'F4',
  NEXT_UNREAD: 'F6',
  TOGGLE_REPLY_MODE: 'F7',
  GIVE_BACK_TO_AI: 'F8',
  QUICK_REPLIES: 'F9',
  CALL: 'F10',
});

// Listed in the shortcuts window, in this order.
export const FUNCTION_KEY_SHORTCUTS = Object.entries(FUNCTION_KEYS).map(
  ([label, key]) => ({ key, label })
);

// Turned off in Profile > Keyboard shortcuts.
export const FUNCTION_KEYS_DISABLED_SETTING = 'function_keys_disabled';

export const areFunctionKeysEnabled = uiSettings =>
  !uiSettings?.[FUNCTION_KEYS_DISABLED_SETTING];

// F1 to F12, as written in the shortcut of a command.
export const isFunctionKeyBinding = binding =>
  typeof binding === 'string' && /^F([1-9]|1[0-2])$/.test(binding);

// What is open on top of the page and closes on its own with Escape: windows,
// menus, lists of options, the emoji picker and the enlarged reply editor.
const OVERLAY_SELECTOR = [
  'dialog[open]',
  '[role="dialog"]',
  '[role="alertdialog"]',
  '[aria-modal="true"]',
  '[role="menu"]',
  '[role="listbox"]',
  '[aria-haspopup][aria-expanded="true"]',
  '.modal-mask',
  '.emoji-dialog',
  '[data-escape-closes]',
].join(',');

const isShown = element => {
  if (element.closest('[hidden], [aria-hidden="true"], [inert]')) return false;
  // Browsers know about display, visibility and closed <details>; the test
  // runner does not, and treats everything as shown.
  if (typeof element.checkVisibility === 'function') {
    return element.checkVisibility({ visibilityProperty: true });
  }
  return true;
};

export const hasOpenOverlay = (root = document) =>
  [...root.querySelectorAll(OVERLAY_SELECTOR)].some(isShown);

// The element with the focus, also inside a web component.
export const deepActiveElement = (root = document) => {
  let element = root.activeElement;
  while (element?.shadowRoot?.activeElement) {
    element = element.shadowRoot.activeElement;
  }
  return element;
};

const TYPEABLE_INPUTS = new Set([
  'text',
  'search',
  'email',
  'url',
  'tel',
  'password',
  'number',
  'date',
  'datetime-local',
  'time',
  'month',
  'week',
]);

export const isTypeableElement = element => {
  if (!element) return false;
  if (element.isContentEditable) return true;
  const tag = element.tagName;
  if (tag === 'TEXTAREA' || tag === 'SELECT') return true;
  if (tag === 'INPUT') return TYPEABLE_INPUTS.has(element.type || 'text');
  return false;
};

const hasModifier = event =>
  event.altKey || event.ctrlKey || event.metaKey || event.shiftKey;

// Escape alone, not while an accent or Asian text is being composed.
export const isPlainEscape = event =>
  event.key === 'Escape' &&
  !event.isComposing &&
  event.keyCode !== 229 &&
  !hasModifier(event);

// F6: the next conversation of the list with unread messages, after the open
// one and going round to the top. The open one only counts when it is the
// last one left.
export const nextUnreadConversationId = (conversations, currentId) => {
  const current = conversations.findIndex(
    ({ id }) => String(id) === String(currentId)
  );
  const ordered =
    current === -1
      ? conversations
      : [
          ...conversations.slice(current + 1),
          ...conversations.slice(0, current + 1),
        ];
  return ordered.find(({ unread_count: unread }) => unread > 0)?.id ?? null;
};
