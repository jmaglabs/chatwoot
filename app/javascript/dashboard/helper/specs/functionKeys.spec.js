import {
  FUNCTION_KEYS,
  FUNCTION_KEY_SHORTCUTS,
  areFunctionKeysEnabled,
  isFunctionKeyBinding,
  hasOpenOverlay,
  isPlainEscape,
  isTypeableElement,
  nextUnreadConversationId,
} from '../functionKeys';

describe('functionKeys', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('leaves F5, F11 and F12 to the browser', () => {
    const keys = Object.values(FUNCTION_KEYS);
    expect(keys).not.toContain('F5');
    expect(keys).not.toContain('F11');
    expect(keys).not.toContain('F12');
    expect(new Set(keys).size).toBe(keys.length);
    expect(FUNCTION_KEY_SHORTCUTS.map(({ key }) => key)).toEqual([
      'F1',
      'F2',
      'F3',
      'F4',
      'F6',
      'F7',
      'F8',
      'F9',
      'F10',
    ]);
  });

  it('keeps the F keys on unless turned off', () => {
    expect(areFunctionKeysEnabled({})).toBe(true);
    expect(areFunctionKeysEnabled(undefined)).toBe(true);
    expect(areFunctionKeysEnabled({ function_keys_disabled: true })).toBe(
      false
    );
  });

  it('tells F1 to F12 apart from other shortcuts', () => {
    ['F1', 'F4', 'F10', 'F12'].forEach(binding =>
      expect(isFunctionKeyBinding(binding)).toBe(true)
    );
    ['F0', 'F13', 'Alt+KeyF', '$mod+KeyK', undefined].forEach(binding =>
      expect(isFunctionKeyBinding(binding)).toBe(false)
    );
  });

  describe('hasOpenOverlay', () => {
    it.each([
      '<div role="dialog"></div>',
      '<dialog open></dialog>',
      '<ul role="menu"></ul>',
      '<ul role="listbox"></ul>',
      '<button aria-haspopup="menu" aria-expanded="true"></button>',
      '<div class="modal-mask"></div>',
      '<div class="emoji-dialog"></div>',
      '<div data-escape-closes></div>',
    ])('sees %s', html => {
      document.body.innerHTML = html;
      expect(hasOpenOverlay()).toBe(true);
    });

    it.each([
      '<dialog></dialog>',
      '<button aria-haspopup="menu" aria-expanded="false"></button>',
      '<div hidden><div role="dialog"></div></div>',
      '<div aria-hidden="true"><ul role="menu"></ul></div>',
      '<div role="status"></div>',
    ])('ignores %s', html => {
      document.body.innerHTML = html;
      expect(hasOpenOverlay()).toBe(false);
    });
  });

  it('knows where the agent types', () => {
    const make = html => {
      document.body.innerHTML = html;
      return document.body.firstElementChild;
    };
    expect(isTypeableElement(make('<textarea></textarea>'))).toBe(true);
    expect(isTypeableElement(make('<input>'))).toBe(true);
    expect(isTypeableElement(make('<input type="search">'))).toBe(true);
    expect(isTypeableElement(make('<input type="checkbox">'))).toBe(false);
    expect(isTypeableElement(make('<button></button>'))).toBe(false);
    const editable = make('<div contenteditable="true"></div>');
    Object.defineProperty(editable, 'isContentEditable', { value: true });
    expect(isTypeableElement(editable)).toBe(true);
    expect(isTypeableElement(null)).toBe(false);
  });

  it('takes Escape alone, not with a modifier or while composing', () => {
    const key = init =>
      new KeyboardEvent('keydown', { key: 'Escape', ...init });
    expect(isPlainEscape(key())).toBe(true);
    expect(isPlainEscape(key({ shiftKey: true }))).toBe(false);
    expect(isPlainEscape(key({ metaKey: true }))).toBe(false);
    expect(isPlainEscape(key({ isComposing: true }))).toBe(false);
    expect(isPlainEscape(new KeyboardEvent('keydown', { key: 'Enter' }))).toBe(
      false
    );
  });

  describe('nextUnreadConversationId', () => {
    const list = [
      { id: 1, unread_count: 2 },
      { id: 2, unread_count: 0 },
      { id: 3, unread_count: 0 },
      { id: 4, unread_count: 1 },
    ];

    it('takes the next unread one after the open conversation', () => {
      expect(nextUnreadConversationId(list, '2')).toBe(4);
      expect(nextUnreadConversationId(list, 1)).toBe(4);
    });

    it('goes round to the top of the list', () => {
      expect(nextUnreadConversationId(list, 4)).toBe(1);
    });

    it('starts at the top with no open conversation', () => {
      expect(nextUnreadConversationId(list, undefined)).toBe(1);
    });

    it('finds nothing when all is read', () => {
      expect(
        nextUnreadConversationId([{ id: 5, unread_count: 0 }], 5)
      ).toBeNull();
      expect(nextUnreadConversationId([], 5)).toBeNull();
    });
  });
});
