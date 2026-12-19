import { onBeforeUnmount, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { isEscape } from 'shared/helpers/KeyboardHelpers';

// `@chatwoot/prosemirror-schema` ships its texts in English only.
const TEXT_KEYS = {
  'Toggle strong style': 'EDITOR_MENU.BOLD',
  'Toggle emphasis': 'EDITOR_MENU.ITALIC',
  'Toggle code font': 'EDITOR_MENU.CODE',
  'Toggle strikethrough': 'EDITOR_MENU.STRIKETHROUGH',
  'Add or remove link': 'EDITOR_MENU.LINK',
  'Wrap in bullet list': 'EDITOR_MENU.BULLET_LIST',
  'Wrap in ordered list': 'EDITOR_MENU.ORDERED_LIST',
  'Undo last change': 'EDITOR_MENU.UNDO',
  'Redo last undone change': 'EDITOR_MENU.REDO',
  'Heading 1': 'EDITOR_MENU.HEADING_1',
  'Heading 2': 'EDITOR_MENU.HEADING_2',
  'Heading 3': 'EDITOR_MENU.HEADING_3',
  'Upload image': 'EDITOR_MENU.IMAGE',
  'Insert table': 'EDITOR_MENU.TABLE',
  'Create a link': 'EDITOR_MENU.LINK_PROMPT.TITLE',
  'Create Link': 'EDITOR_MENU.LINK_PROMPT.SUBMIT',
  Cancel: 'EDITOR_MENU.LINK_PROMPT.CANCEL',
  'Insert above': 'EDITOR_MENU.TABLE_MENU.INSERT_ABOVE',
  'Insert below': 'EDITOR_MENU.TABLE_MENU.INSERT_BELOW',
  'Insert left': 'EDITOR_MENU.TABLE_MENU.INSERT_LEFT',
  'Insert right': 'EDITOR_MENU.TABLE_MENU.INSERT_RIGHT',
  'Clear contents': 'EDITOR_MENU.TABLE_MENU.CLEAR_CONTENTS',
  'Delete row': 'EDITOR_MENU.TABLE_MENU.DELETE_ROW',
  'Delete column': 'EDITOR_MENU.TABLE_MENU.DELETE_COLUMN',
  'Delete table': 'EDITOR_MENU.TABLE_MENU.DELETE_TABLE',
};

const LINK_PROMPT = '.ProseMirror-prompt-backdrop';
const POPUPS = `${LINK_PROMPT}, .pm-table-menu`;

/**
 * Translates the texts of the rich text editor. Pass `translateEditorText` to the
 * EditorView as its `translate` prop for the toolbar. The link prompt and the table
 * menu have no such option: they are added to the body, so they are translated there.
 */
export function useEditorTranslations() {
  const { t } = useI18n();

  const translateEditorText = text =>
    Object.hasOwn(TEXT_KEYS, text) ? t(TEXT_KEYS[text]) : text;

  const translatePopup = popup => {
    const texts = document.createTreeWalker(popup, NodeFilter.SHOW_TEXT);
    while (texts.nextNode()) {
      const { currentNode: node } = texts;
      const translated = translateEditorText(node.data);
      if (translated !== node.data) node.data = translated;
    }
  };

  // Escape closes the prompt only, not the window that holds the editor.
  const keepEscapeInside = event => {
    if (isEscape(event)) event.stopPropagation();
  };

  const observer = new MutationObserver(mutations => {
    mutations.forEach(({ addedNodes }) => {
      addedNodes.forEach(node => {
        if (!(node instanceof Element) || !node.matches(POPUPS)) return;
        translatePopup(node);
        if (node.matches(LINK_PROMPT)) {
          node.addEventListener('keydown', keepEscapeInside);
        }
      });
    });
  });

  onMounted(() => observer.observe(document.body, { childList: true }));
  onBeforeUnmount(() => observer.disconnect());

  return { translateEditorText };
}
