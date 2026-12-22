import { FUNCTION_KEYS } from 'dashboard/helper/functionKeys';

// Each action has one shortcut. Where an F key did the same as an older
// Alt/Ctrl combination, the F key stays: it works with the cursor in the reply
// box too (F1 the list, F4 resolve or reopen, F7 reply or private note).

// MOD is Ctrl on Windows and ⌘ (Command) on a Mac, as the code binds it.
export const KEYS = {
  MOD: 'MOD',
  ALT: 'ALT',
  SHIFT: 'SHIFT',
  ESC: 'Esc',
  UP: '↑',
  DOWN: '↓',
};

export const PLATFORMS = { WINDOWS: 'windows', MAC: 'mac' };

const KEY_NAMES = {
  [PLATFORMS.WINDOWS]: { MOD: 'Ctrl', ALT: 'Alt', SHIFT: 'Shift' },
  [PLATFORMS.MAC]: { MOD: '⌘', ALT: '⌥', SHIFT: '⇧' },
};

export const keyName = (key, platform) => KEY_NAMES[platform]?.[key] ?? key;

export const SHORTCUT_SECTIONS = ['CONVERSATION', 'REPLY', 'NAVIGATION'];

const fKey = (id, section, label) => ({
  id,
  section,
  label,
  functionKey: true,
  combos: [[FUNCTION_KEYS[label]]],
  keySet: [FUNCTION_KEYS[label]],
});

// combos: what to press, one list per combination ("or" between them).
// keySet: the binding in code, also shown in the command bar.
export const SHORTCUT_KEYS = [
  {
    id: 'leave_conversation',
    section: 'CONVERSATION',
    label: 'LEAVE_CONVERSATION',
    hint: 'LEAVE_CONVERSATION',
    combos: [[KEYS.ESC]],
    keySet: ['Escape'],
  },
  fKey('assign_to_me', 'CONVERSATION', 'ASSIGN_TO_ME'),
  fKey('resolve_or_reopen', 'CONVERSATION', 'RESOLVE_OR_REOPEN'),
  {
    id: 'resolve_and_next',
    section: 'CONVERSATION',
    label: 'RESOLVE_AND_NEXT',
    combos: [[KEYS.MOD, KEYS.ALT, 'E']],
    keySet: ['$mod+Alt+KeyE'],
  },
  fKey('next_unread', 'CONVERSATION', 'NEXT_UNREAD'),
  {
    id: 'previous_or_next_conversation',
    section: 'CONVERSATION',
    label: 'PREVIOUS_OR_NEXT_CONVERSATION',
    combos: [
      [KEYS.ALT, 'J'],
      [KEYS.ALT, 'K'],
    ],
    keySet: ['Alt+KeyJ', 'Alt+KeyK'],
  },
  {
    id: 'snooze',
    section: 'CONVERSATION',
    label: 'SNOOZE',
    combos: [[KEYS.ALT, 'M']],
    keySet: ['Alt+KeyM'],
  },
  fKey('give_back_to_ai', 'CONVERSATION', 'GIVE_BACK_TO_AI'),
  fKey('call', 'CONVERSATION', 'CALL'),
  fKey('toggle_reply_mode', 'REPLY', 'TOGGLE_REPLY_MODE'),
  fKey('quick_replies', 'REPLY', 'QUICK_REPLIES'),
  {
    id: 'add_attachment',
    section: 'REPLY',
    label: 'ADD_ATTACHMENT',
    combos: [[KEYS.MOD, KEYS.ALT, 'A']],
    keySet: ['$mod+Alt+KeyA'],
  },
  fKey('shortcuts', 'NAVIGATION', 'SHORTCUTS'),
  fKey('search', 'NAVIGATION', 'SEARCH'),
  {
    id: 'command_menu',
    section: 'NAVIGATION',
    label: 'COMMAND_MENU',
    combos: [[KEYS.MOD, 'K']],
    keySet: ['$mod+KeyK'],
  },
  {
    id: 'next_tab',
    section: 'NAVIGATION',
    label: 'NEXT_TAB',
    combos: [[KEYS.ALT, 'N']],
    keySet: ['Alt+KeyN'],
  },
  {
    id: 'go_to_conversations',
    section: 'NAVIGATION',
    label: 'GO_TO_CONVERSATIONS',
    combos: [[KEYS.ALT, 'C']],
    keySet: ['Alt+KeyC'],
  },
  {
    id: 'go_to_contacts',
    section: 'NAVIGATION',
    label: 'GO_TO_CONTACTS',
    combos: [[KEYS.ALT, 'V']],
    keySet: ['Alt+KeyV'],
  },
  {
    id: 'go_to_reports',
    section: 'NAVIGATION',
    label: 'GO_TO_REPORTS',
    combos: [[KEYS.ALT, 'R']],
    keySet: ['Alt+KeyR'],
  },
  {
    id: 'go_to_settings',
    section: 'NAVIGATION',
    label: 'GO_TO_SETTINGS',
    combos: [[KEYS.ALT, 'S']],
    keySet: ['Alt+KeyS'],
  },
  {
    id: 'toggle_contact_panel',
    section: 'NAVIGATION',
    label: 'TOGGLE_CONTACT_PANEL',
    combos: [[KEYS.ALT, 'O']],
    keySet: ['Alt+KeyO'],
  },
  {
    id: 'move_in_lists',
    section: 'NAVIGATION',
    label: 'MOVE_IN_LISTS',
    combos: [[KEYS.UP, KEYS.DOWN]],
    keySet: ['ArrowUp', 'ArrowDown'],
  },
];
