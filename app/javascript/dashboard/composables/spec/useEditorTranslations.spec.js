import { mount } from '@vue/test-utils';
import {
  buildEditor,
  EditorState,
  EditorView,
  fullSchema,
} from '@chatwoot/prosemirror-schema';
import { withFullI18n } from 'test-i18n';
import { nextTick } from 'vue';
import { useEditorTranslations } from '../useEditorTranslations';

withFullI18n('pt_BR');

const MENU_OPTIONS = [
  'strong',
  'em',
  'code',
  'strike',
  'link',
  'bulletList',
  'orderedList',
  'undo',
  'redo',
  'h1',
  'h2',
  'h3',
  'imageUpload',
  'insertTable',
];

let wrapper;

const mountToolbar = () => {
  wrapper = mount({
    setup: useEditorTranslations,
    template: '<div ref="editor" />',
    mounted() {
      this.view = new EditorView(this.$refs.editor, {
        state: EditorState.create({
          schema: fullSchema,
          plugins: buildEditor({
            schema: fullSchema,
            enabledMenuOptions: MENU_OPTIONS,
          }),
        }),
        translate: this.translateEditorText,
      });
    },
    beforeUnmount() {
      this.view.destroy();
    },
  });
};

const addToBody = html => {
  document.body.insertAdjacentHTML('beforeend', html);
  return document.body.lastElementChild;
};

describe('useEditorTranslations', () => {
  beforeEach(mountToolbar);

  afterEach(() => {
    wrapper.unmount();
    document.body.innerHTML = '';
  });

  it('translates every toolbar button', () => {
    const titles = [...wrapper.element.querySelectorAll('[title]')].map(
      button => button.title
    );

    expect(titles).toEqual([
      'Negrito',
      'Itálico',
      'Código',
      'Tachado',
      'Adicionar ou remover link',
      'Lista com marcadores',
      'Lista numerada',
      'Desfazer',
      'Refazer',
      'Título 1',
      'Título 2',
      'Título 3',
      'Enviar imagem',
      'Inserir tabela',
    ]);
  });

  it('translates the link prompt', async () => {
    const prompt = addToBody(
      `<dialog class="ProseMirror-prompt-backdrop"><h5>Create a link</h5>
       <button>Create Link</button><button>Cancel</button></dialog>`
    );
    await nextTick();
    expect(prompt.textContent).toMatch(/Criar um link\s+Criar linkCancelar/);
  });

  it('keeps Escape inside the link prompt', async () => {
    const onEscape = vi.fn();
    document.addEventListener('keydown', onEscape, { once: true });
    const prompt = addToBody(
      '<dialog class="ProseMirror-prompt-backdrop"><input /></dialog>'
    );
    await nextTick();

    prompt.firstElementChild.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })
    );
    document.removeEventListener('keydown', onEscape);

    expect(onEscape).not.toHaveBeenCalled();
  });

  it('translates the table menu and leaves other content alone', async () => {
    const menu = addToBody(
      '<div class="pm-table-menu"><button>Insert above</button><button>Delete row</button></div>'
    );
    const other = addToBody('<div>Cancel</div>');
    await nextTick();

    expect(menu.textContent).toBe('Inserir acimaExcluir linha');
    expect(other.textContent).toBe('Cancel');
  });
});
