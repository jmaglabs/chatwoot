const keyboardEventsMock = vi.hoisted(() => ({
  mountedCallbacks: [],
  unmountedCallbacks: [],
  registeredKeybindings: {},
}));

vi.mock('vue', async importOriginal => ({
  ...(await importOriginal()),
  onMounted: vi.fn(callback =>
    keyboardEventsMock.mountedCallbacks.push(callback)
  ),
  onUnmounted: vi.fn(callback =>
    keyboardEventsMock.unmountedCallbacks.push(callback)
  ),
}));

vi.mock('dashboard/composables/useDetectKeyboardLayout', () => ({
  useDetectKeyboardLayout: vi.fn(() => Promise.resolve('QWERTY')),
}));

vi.mock('tinykeys', () => ({
  createKeybindingsHandler: vi.fn(keybindings => {
    keyboardEventsMock.registeredKeybindings = keybindings;
    return event => keybindings[event.shortcut]?.(event);
  }),
}));

import { useDetectKeyboardLayout } from 'dashboard/composables/useDetectKeyboardLayout';
import {
  useKeyboardEvents,
  typesCharacter,
} from 'dashboard/composables/useKeyboardEvents';
import { LAYOUT_QWERTZ } from 'shared/helpers/KeyboardHelpers';

const mount = async events => {
  useKeyboardEvents(events);
  await keyboardEventsMock.mountedCallbacks[0]();
  return keyboardEventsMock.registeredKeybindings;
};

describe('useKeyboardEvents', () => {
  beforeEach(() => {
    keyboardEventsMock.mountedCallbacks = [];
    keyboardEventsMock.unmountedCallbacks = [];
    keyboardEventsMock.registeredKeybindings = {};
  });

  it('should be defined', () => {
    expect(useKeyboardEvents).toBeDefined();
  });

  it('should return a function', () => {
    expect(useKeyboardEvents).toBeInstanceOf(Function);
  });

  it('registers keybindings on mount and removes the listener on unmount', async () => {
    const addEventListener = vi.spyOn(document, 'addEventListener');

    const keybindings = await mount({ 'ALT+KeyL': () => {} });
    expect(Object.keys(keybindings)).toEqual(['ALT+KeyL']);

    const { signal } = addEventListener.mock.calls[0][2];
    expect(signal.aborted).toBe(false);

    keyboardEventsMock.unmountedCallbacks[0]();
    expect(signal.aborted).toBe(true);
  });

  it('prefixes Shift on QWERTZ layouts for the affected keys', async () => {
    useDetectKeyboardLayout.mockResolvedValueOnce(LAYOUT_QWERTZ);

    const keybindings = await mount({ 'Alt+KeyL': () => {} });

    expect(Object.keys(keybindings)).toEqual(['Shift+Alt+KeyL']);
  });

  it('ignores shortcuts on focused typeable elements by default', async () => {
    const action = vi.fn();
    const keybindings = await mount({
      'Alt+KeyL': { action, allowOnFocusedInput: false },
    });

    keybindings['Alt+KeyL']({ target: document.createElement('textarea') });

    expect(action).not.toHaveBeenCalled();
  });

  it('runs shortcuts on focused typeable elements when allowed', async () => {
    const action = vi.fn();
    const keybindings = await mount({
      'Alt+KeyL': { action, allowOnFocusedInput: true },
    });

    keybindings['Alt+KeyL']({ target: document.createElement('textarea') });

    expect(action).toHaveBeenCalledTimes(1);
  });

  it('skips a shortcut that types a character while typing', async () => {
    const action = vi.fn();
    const keybindings = await mount({
      'Alt+KeyM': { action, allowOnFocusedInput: true },
    });
    const target = document.createElement('textarea');

    // ⌥ M on a Mac types "µ"; AltGr gives other characters on Windows
    keybindings['Alt+KeyM']({ target, altKey: true, code: 'KeyM', key: 'µ' });
    expect(action).not.toHaveBeenCalled();

    keybindings['Alt+KeyM']({ target, altKey: true, code: 'KeyM', key: 'm' });
    expect(action).toHaveBeenCalledTimes(1);
  });
});

describe('typesCharacter', () => {
  it('tells a typed character from a shortcut', () => {
    expect(typesCharacter({ altKey: true, code: 'KeyJ', key: '∆' })).toBe(true);
    expect(typesCharacter({ altKey: true, code: 'KeyE', key: 'Dead' })).toBe(
      true
    );
    expect(
      typesCharacter({ altKey: true, ctrlKey: true, code: 'KeyA', key: 'á' })
    ).toBe(true);
    expect(typesCharacter({ altKey: true, code: 'KeyJ', key: 'j' })).toBe(
      false
    );
    expect(typesCharacter({ altKey: true, code: 'KeyJ', key: 'J' })).toBe(
      false
    );
    expect(
      typesCharacter({ altKey: true, metaKey: true, code: 'KeyE', key: '´' })
    ).toBe(false);
    expect(typesCharacter({ altKey: false, code: 'KeyA', key: 'x' })).toBe(
      false
    );
    expect(typesCharacter({ altKey: true, code: 'Digit1', key: '¡' })).toBe(
      false
    );
  });
});
