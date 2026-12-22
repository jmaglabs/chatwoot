import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useHelpCommands } from '../useHelpCommands';
import { SHORTCUT_KEYS } from 'dashboard/components/widgets/modal/constants';

vi.mock('vue-i18n');
vi.mock('dashboard/composables/store');
vi.mock('dashboard/composables/useUISettings');

describe('useHelpCommands', () => {
  let customBranded;
  let uiSettings;

  beforeEach(() => {
    customBranded = false;
    uiSettings = {};
    useUISettings.mockReturnValue({
      uiSettings: {
        get value() {
          return uiSettings;
        },
      },
    });
    useI18n.mockReturnValue({ t: key => key });
    useMapGetter.mockImplementation(() => ({
      get value() {
        return customBranded;
      },
    }));
  });

  it('links to the documentation unless the instance is custom branded', () => {
    expect(useHelpCommands().helpCommands.value[0].id).toBe('read_docs');
    customBranded = true;
    expect(useHelpCommands().helpCommands.value[0].id).toBe(
      'keyboard_shortcuts'
    );
  });

  it('lists every keyboard shortcut under a help page with the ? prefix', () => {
    const { helpCommands } = useHelpCommands();
    const [, page, ...shortcuts] = helpCommands.value;

    expect(page).toEqual(
      expect.objectContaining({ id: 'keyboard_shortcuts', page: true })
    );
    expect(shortcuts).toHaveLength(SHORTCUT_KEYS.length);
    expect(shortcuts[0]).toEqual(
      expect.objectContaining({
        parent: 'keyboard_shortcuts',
        prefix: '?',
        searchFromRoot: false,
        title: 'KEYBOARD_SHORTCUTS.TITLE.LEAVE_CONVERSATION',
      })
    );
    expect(shortcuts[0].shortcut).toEqual([['⎋']]);
    expect(page.shortcut).toEqual(['F1']);
    const previousOrNext = shortcuts.find(
      ({ id }) => id === 'shortcut-PREVIOUS_OR_NEXT_CONVERSATION'
    );
    expect(previousOrNext.shortcut.map(keys => keys.at(-1))).toEqual([
      'J',
      'K',
    ]);
  });

  it('hides F1 and the F key shortcuts when the F keys are off', () => {
    uiSettings = { function_keys_disabled: true };
    const { helpCommands } = useHelpCommands();
    const [, page, ...shortcuts] = helpCommands.value;

    expect(page.shortcut).toBeUndefined();
    expect(shortcuts).toHaveLength(
      SHORTCUT_KEYS.filter(({ functionKey }) => !functionKey).length
    );
    expect(shortcuts.flatMap(({ shortcut }) => shortcut.flat())).not.toEqual(
      expect.arrayContaining([expect.stringMatching(/^F\d/)])
    );
    expect(shortcuts.map(({ id }) => id)).toContain('shortcut-COMMAND_MENU');
  });
});
