import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import TextBubble from '../Text/Index.vue';
import { whatsappBold } from '../Text/templateHelper';
import { provideMessageContext } from '../../provider.js';

const { alert, copy } = vi.hoisted(() => ({ alert: vi.fn(), copy: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: copy }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => ({})),
}));
vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({
    hasTranslations: ref(false),
    translationContent: ref(''),
  }),
}));

withFullI18n('pt_BR');

const mountBubble = (templatePreview, contentAttributes = {}) => {
  const TestHost = defineComponent({
    components: { TextBubble },
    setup() {
      provideMessageContext({
        id: ref(1),
        content: ref('Texto da mensagem'),
        attachments: ref([]),
        contentAttributes: ref(contentAttributes),
        messageType: ref(1),
        contactSide: ref(false),
        status: ref('sent'),
        showingOriginal: ref(false),
        isCaptainMessage: ref(false),
        templatePreview: ref(templatePreview),
      });
    },
    template: '<TextBubble />',
  });
  return mount(TestHost, {
    global: {
      stubs: {
        BaseBubble: { template: '<div><slot /></div>' },
        FormattedContent: {
          props: ['content'],
          template: '<p data-body>{{ content }}</p>',
        },
        AttachmentChips: true,
        TranslationToggle: true,
        Transition: false,
      },
    },
  });
};

describe('whatsappBold', () => {
  it('turns WhatsApp bold into Markdown bold and leaves the rest alone', () => {
    expect(whatsappBold('Olá *Ana Lima*, total (*R$ 10*)\n*Obrigado*')).toBe(
      'Olá **Ana Lima**, total (**R$ 10**)\n**Obrigado**'
    );
    ['2*3*4', '* item', '**pronto**', 'a * b * c', '*aberto'].forEach(text =>
      expect(whatsappBold(text)).toBe(text)
    );
    expect(whatsappBold(undefined)).toBeUndefined();
  });
});

describe('Template message bubble', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows badge, title, body, footer and buttons, in this order', () => {
    const wrapper = mountBubble({
      name: 'pedido_exemplo',
      header: { type: 'text', text: 'Título Exemplo' },
      body: 'Olá Ana',
      footer: 'Loja Exemplo',
      buttons: [{ type: 'quick_reply', text: 'Sair' }],
    });
    expect(wrapper.text()).toMatch(
      /^Template: pedido_exemplo\s*Título Exemplo\s*Olá Ana\s*Loja Exemplo\s*Sair$/
    );
  });

  it('opens links in a new tab, copies codes and leaves the rest without action', async () => {
    copy.mockResolvedValue();
    const wrapper = mountBubble({
      name: 'modelo',
      buttons: [
        { type: 'url', text: 'Abrir', url: 'https://loja.example.com/p' },
        { type: 'copy_code', text: 'Copiar', code: 'PROMO10' },
        { type: 'phone', text: 'Ligar', phone: '+5511900000000' },
        { type: 'flow', text: 'Formulário' },
      ],
    });

    const link = wrapper.find('[data-template-button="url"]');
    expect(link.attributes()).toMatchObject({
      href: 'https://loja.example.com/p',
      target: '_blank',
      rel: 'noopener noreferrer',
    });
    await wrapper.find('[data-template-button="copy_code"]').trigger('click');
    expect(copy).toHaveBeenCalledWith('PROMO10');
    expect(alert).toHaveBeenCalledWith('Código copiado');
    expect(wrapper.find('[data-template-button="phone"]').element.tagName).toBe(
      'DIV'
    );
    expect(wrapper.find('[data-template-button="flow"]').element.tagName).toBe(
      'DIV'
    );
  });

  it('never links an address that is not http or https', () => {
    const unsafe = ['javascript', 'alert(1)'].join(':');
    const wrapper = mountBubble({
      name: 'modelo',
      header: { type: 'document', url: unsafe, name: 'exemplo.pdf' },
      buttons: [{ type: 'url', text: 'Abrir', url: unsafe }],
    });
    expect(wrapper.find('a').exists()).toBe(false);
    expect(wrapper.text()).toContain('exemplo.pdf');
  });

  it('shows the document with name, type and download', () => {
    const wrapper = mountBubble({
      name: 'modelo',
      header: {
        type: 'document',
        url: 'https://arquivos.example.com/1.pdf',
        name: 'fatura_exemplo.pdf',
      },
    });
    const card = wrapper.find('[data-template-file]');
    expect(card.text()).toContain('fatura_exemplo.pdf');
    expect(card.text()).toMatch(/pdf$/i);
    expect(wrapper.find('[data-template-download]').attributes('href')).toBe(
      'https://arquivos.example.com/1.pdf'
    );
  });

  it.each(['image', 'video'])(
    'shows the %s and falls back to a file card when it does not load',
    async type => {
      const wrapper = mountBubble({
        name: 'modelo',
        header: { type, url: 'https://arquivos.example.com/arquivo' },
      });
      const media = wrapper.find(type === 'image' ? 'img' : 'video');
      expect(media.attributes('src')).toBe(
        'https://arquivos.example.com/arquivo'
      );
      await media.trigger('error');
      expect(wrapper.find('[data-template-file]').exists()).toBe(true);
    }
  );

  describe('when the copy asks the media of the title to wait', () => {
    const address = 'https://arquivos.example.com/arquivo';
    const mountWaiting = (type, url = address) =>
      mountBubble({ name: 'modelo', header: { type, url, load: 'click' } });

    it.each([
      ['image', 'img', 'Mostrar imagem'],
      ['video', 'video', 'Mostrar vídeo'],
    ])('loads the %s only after a click', async (type, tag, label) => {
      const wrapper = mountWaiting(type);
      expect(wrapper.find('[src]').exists()).toBe(false);
      expect(
        wrapper.find('[data-template-download]').attributes()
      ).toMatchObject({
        href: address,
        target: '_blank',
        rel: 'noopener noreferrer',
      });
      const button = wrapper.find('[data-template-show]');
      expect(button.text()).toBe(label);

      await button.trigger('click');
      expect(wrapper.find(tag).attributes('src')).toBe(address);
      expect(wrapper.find('[data-template-show]').exists()).toBe(false);

      await wrapper.find(tag).trigger('error');
      expect(wrapper.find('[data-template-file]').exists()).toBe(true);
      expect(wrapper.find('[data-template-show]').exists()).toBe(false);
    });

    it('keeps the document as a card with its link, which loads nothing', () => {
      const wrapper = mountWaiting('document');
      expect(wrapper.find('[data-template-download]').attributes('href')).toBe(
        address
      );
      expect(wrapper.find('[data-template-show]').exists()).toBe(false);
      expect(wrapper.find('[src]').exists()).toBe(false);
    });

    it('offers nothing to load when the address is not http or https', () => {
      const wrapper = mountWaiting('image', 'ftp://arquivos.example.com/a.jpg');
      expect(wrapper.find('[data-template-file]').exists()).toBe(true);
      expect(wrapper.find('[data-template-show]').exists()).toBe(false);
      expect(wrapper.find('a, [src]').exists()).toBe(false);
    });
  });

  it('shows the location with a map link', () => {
    const wrapper = mountBubble({
      name: 'modelo',
      header: {
        type: 'location',
        latitude: '-23.5',
        longitude: '-46.6',
        name: 'Loja Exemplo',
      },
    });
    const card = wrapper.find('[data-template-location]');
    expect(card.text()).toContain('Loja Exemplo');
    expect(card.find('a').attributes('href')).toBe(
      'https://maps.google.com/?q=-23.5,-46.6'
    );
  });

  it('shows only the badge over the text when just the name is known', () => {
    const wrapper = mountBubble({ name: 'modelo_antigo' });
    expect(wrapper.text()).toContain('modelo_antigo');
    expect(wrapper.find('[data-body]').text()).toBe('Texto da mensagem');
    expect(wrapper.find('[data-template-button]').exists()).toBe(false);
    expect(wrapper.find('[data-template-footer]').exists()).toBe(false);
  });

  it('does not change other messages', () => {
    const wrapper = mountBubble(null);
    expect(wrapper.find('[data-template-badge]').exists()).toBe(false);
    expect(wrapper.find('[data-body]').text()).toBe('Texto da mensagem');
  });

  it('does not repeat the Flow button in the Flow details', () => {
    const wrapper = mountBubble(
      { name: 'modelo', buttons: [{ type: 'flow', text: 'Abrir cadastro' }] },
      { whatsappFlow: { cta: 'Abrir cadastro', name: 'Cadastro' } }
    );
    expect(wrapper.text().match(/Abrir cadastro/g)).toHaveLength(1);
    expect(wrapper.find('[data-whatsapp-flow]').text()).toContain('Cadastro');
  });
});
