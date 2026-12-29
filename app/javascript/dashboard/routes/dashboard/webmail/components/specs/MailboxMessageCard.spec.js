import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MailboxMessageCard from '../MailboxMessageCard.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

withFullI18n('pt_BR');

const thread = {
  id: 41,
  inbox_email: 'contato@empresa.com',
  inbox_name: 'Contato',
  contact: { name: 'Ana', email: 'ana@cliente.com' },
};

const failedMessage = (
  externalError = 'SMTP is not configured for this inbox.'
) => ({
  id: 9,
  message_type: 1,
  content: 'Teste',
  private: false,
  status: 'failed',
  created_at: 1765900000,
  content_attributes: { external_error: externalError },
});

const mountCard = (props = {}) =>
  mount(MailboxMessageCard, {
    props: { message: failedMessage(), thread, ...props },
    global: {
      directives: { dompurifyHtml: () => {} },
      stubs: {
        Avatar: true,
        EmailBody: true,
        DropdownMenu: true,
        Button: {
          props: ['label', 'disabled', 'isLoading'],
          emits: ['click'],
          template:
            '<button type="button" :disabled="disabled" @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

describe('MailboxMessageCard failed delivery', () => {
  it('explains the failure without offering answers to a role that only reads', async () => {
    denied.add('conversation_reply');
    const wrapper = mountCard();
    await find(wrapper, 'message-failed').trigger('click');

    expect(find(wrapper, 'message-failure-title').exists()).toBe(true);
    expect(find(wrapper, 'message-retry').exists()).toBe(false);
    expect(find(wrapper, 'message-reply').exists()).toBe(false);
    expect(find(wrapper, 'message-more').exists()).toBe(false);
  });

  it('explains the reason on hover', () => {
    const badge = find(mountCard(), 'message-failed');

    expect(badge.text()).toContain('Não entregue');
    expect(badge.attributes('title')).toContain('SMTP não configurado');
  });

  it('opens the reason, the technical detail and the retry button on click', async () => {
    const wrapper = mountCard({
      message: failedMessage(
        'Net::SMTPAuthenticationError: 535 5.7.8 Username and Password not accepted'
      ),
    });
    expect(find(wrapper, 'message-failure').exists()).toBe(false);

    await find(wrapper, 'message-failed').trigger('click');

    expect(find(wrapper, 'message-failed').attributes('aria-expanded')).toBe(
      'true'
    );
    expect(find(wrapper, 'message-failure-title').text()).toBe(
      'Autenticação recusada'
    );
    expect(find(wrapper, 'message-failure-error').text()).toContain(
      '535 5.7.8'
    );
    expect(find(wrapper, 'message-retry').text()).toBe('Tentar reenviar');
  });

  it('asks to send the message again', async () => {
    const wrapper = mountCard();
    await find(wrapper, 'message-failed').trigger('click');

    await find(wrapper, 'message-retry').trigger('click');

    expect(wrapper.emitted('retry')).toEqual([[failedMessage()]]);
  });

  it('locks the retry button while the request is on its way', async () => {
    const wrapper = mountCard({ retrying: true });
    await find(wrapper, 'message-failed').trigger('click');

    const button = find(wrapper, 'message-retry');
    expect(button.text()).toBe('Reenviando…');
    expect(button.attributes('disabled')).toBeDefined();
  });

  it('explains when no reason was saved', async () => {
    const wrapper = mountCard({ message: failedMessage('') });
    await find(wrapper, 'message-failed').trigger('click');

    expect(find(wrapper, 'message-failure-title').text()).toBe(
      'Motivo não identificado'
    );
    expect(find(wrapper, 'message-failure-error').exists()).toBe(false);
  });

  it('shows no delivery problem for a sent message', () => {
    const wrapper = mountCard({
      message: { ...failedMessage(), status: 'sent' },
    });

    expect(find(wrapper, 'message-failed').exists()).toBe(false);
  });
});

describe('MailboxMessageCard email body', () => {
  // Dark inline colors, white highlights and a script, like the Outlook email
  // that was unreadable in dark mode.
  const DARK_INLINE_HTML =
    '<p style="color:#1f1f1f">Frase principal</p>' +
    '<p><span style="background:white">Atenciosamente.</span></p>' +
    '<img src="https://example.com/logo.png" width="900">' +
    '<script>window.hacked = true</script>';

  const incoming = email => ({
    id: 5,
    message_type: 0,
    content: 'Frase principal',
    private: false,
    status: 'sent',
    created_at: 1765900000,
    content_attributes: { email },
  });

  const mountWithBody = message =>
    mount(MailboxMessageCard, {
      props: { message, thread },
      global: {
        directives: { dompurifyHtml: () => {} },
        stubs: { Avatar: true, DropdownMenu: true, Icon: true },
      },
    });

  it('shows an html email on a light sheet with its own colors', () => {
    const wrapper = mountWithBody(
      incoming({
        html_content: { full: DARK_INLINE_HTML },
        text_content: { full: 'Frase principal' },
      })
    );

    const sheet = find(wrapper, 'email-sheet');
    expect(sheet.exists()).toBe(true);
    expect(sheet.classes()).toEqual(
      expect.arrayContaining(['n-light-scope', 'webmail-email-sheet'])
    );
    const rendered = sheet.find('.letter-render');
    expect(rendered.text()).toContain('Frase principal');
    expect(rendered.text()).toContain('Atenciosamente.');
    expect(rendered.html()).toContain('color:#1f1f1f');
    expect(rendered.find('img').exists()).toBe(true);
    expect(rendered.html()).not.toContain('<script');
    expect(window.hacked).toBeUndefined();
  });

  it('keeps a text only email in the theme', () => {
    const wrapper = mountWithBody(
      incoming({ text_content: { full: 'Só texto\nsegunda linha' } })
    );

    expect(find(wrapper, 'email-sheet').exists()).toBe(false);
    const body = find(wrapper, 'email-text');
    expect(body.classes()).not.toContain('n-light-scope');
    expect(body.find('.letter-render').text()).toContain('Só texto');
  });

  describe('in dark mode', () => {
    beforeEach(() => document.body.classList.add('dark'));
    afterEach(() => document.body.classList.remove('dark'));

    const htmlEmail = () =>
      incoming({
        html_content: { full: DARK_INLINE_HTML },
        text_content: { full: 'Frase principal' },
      });

    it('shows an html email in the theme with neutralized colors', () => {
      const wrapper = mountWithBody(htmlEmail());

      expect(find(wrapper, 'email-sheet').exists()).toBe(false);
      const themed = find(wrapper, 'email-themed');
      expect(themed.classes()).toContain('webmail-email-themed');
      expect(themed.classes()).not.toContain('n-light-scope');
      const rendered = themed.find('.letter-render');
      expect(rendered.text()).toContain('Frase principal');
      expect(rendered.text()).toContain('Atenciosamente.');
      expect(rendered.html()).not.toContain('#1f1f1f');
      expect(rendered.html()).not.toContain('background:white');
      expect(rendered.find('img').exists()).toBe(true);
      expect(rendered.html()).not.toContain('<script');
    });

    it('shows the original on the light sheet on request', async () => {
      const wrapper = mountWithBody(htmlEmail());
      const toggle = find(wrapper, 'email-view-original');
      expect(toggle.text()).toBe('Ver original');

      await toggle.trigger('click');

      const sheet = find(wrapper, 'email-sheet');
      expect(sheet.classes()).toContain('n-light-scope');
      expect(sheet.find('.letter-render').html()).toContain('color:#1f1f1f');
      expect(find(wrapper, 'email-view-original').text()).toBe(
        'Voltar ao tema escuro'
      );
    });

    it('keeps a text only email in the theme without the toggle', () => {
      const wrapper = mountWithBody(
        incoming({ text_content: { full: 'Só texto' } })
      );

      expect(find(wrapper, 'email-text').exists()).toBe(true);
      expect(find(wrapper, 'email-view-original').exists()).toBe(false);
    });
  });

  it('has no view original toggle in light mode', () => {
    const wrapper = mountWithBody(
      incoming({
        html_content: { full: DARK_INLINE_HTML },
        text_content: { full: 'Frase principal' },
      })
    );

    expect(find(wrapper, 'email-view-original').exists()).toBe(false);
  });
});

describe('MailboxMessageCard full header and attachments', () => {
  const LONG_FILE =
    'https://example.com/rails/active_storage/proposta-comercial-revisada-para-assinatura-final-dezembro.pdf';

  const longMessage = {
    id: 7,
    message_type: 0,
    content: 'Segue a proposta',
    private: false,
    status: 'sent',
    created_at: 1765900000,
    sender: {
      name: 'Bruno Exemplo',
      email: 'bruno.exemplo.financeiro@empresa-ficticia.com.br',
    },
    content_attributes: {
      email: {
        from: ['bruno.exemplo.financeiro@empresa-ficticia.com.br'],
        to: ['contato@empresa.com'],
        cc: ['carla.ficticia@exemplo.com', 'diego.ficticio@exemplo.com'],
        text_content: { full: 'Segue a proposta' },
      },
    },
    attachments: [{ id: 1, file_type: 'file', data_url: LONG_FILE }],
  };

  const mountLong = () =>
    mount(MailboxMessageCard, {
      props: { message: longMessage, thread },
      global: {
        directives: { dompurifyHtml: () => {} },
        stubs: {
          Avatar: true,
          DropdownMenu: true,
          Icon: true,
          EmailBody: true,
        },
      },
    });

  it('shows the whole recipient line, wrapped instead of cut', () => {
    const recipients = find(mountLong(), 'message-recipients');

    expect(recipients.text()).toContain('carla.ficticia@exemplo.com');
    expect(recipients.text()).toContain('diego.ficticio@exemplo.com');
    expect(recipients.classes()).not.toContain('truncate');
    expect(recipients.classes()).toContain('break-words');
  });

  it('shows the whole attachment name, wrapped instead of cut', () => {
    const wrapper = mountLong();
    const link = find(wrapper, 'attachment-file');
    const name = find(wrapper, 'attachment-file-name');

    expect(name.text()).toBe(
      'proposta-comercial-revisada-para-assinatura-final-dezembro.pdf'
    );
    expect(name.classes()).not.toContain('truncate');
    expect(link.classes()).not.toContain('h-9');
    expect(link.classes()).toContain('max-w-full');
  });
});

describe('MailboxMessageCard with an email of the provider', () => {
  const message = {
    id: '9-31',
    message_type: 0,
    content: 'Segue a proposta',
    created_at: 1765900000,
    sender: { name: 'Ana', email: 'ana@exemplo.com' },
    attachments: [],
    content_attributes: { email: { from: ['ana@exemplo.com'] } },
    remote_attachments: [
      { index: 0, name: 'proposta.pdf', size: 2048 },
      { index: 2, name: 'planilha.xlsx', size: 10 },
    ],
  };

  it('downloads its files on request, one at a time', async () => {
    const wrapper = mountCard({ message });
    const file = find(wrapper, 'remote-attachment-2');

    expect(find(wrapper, 'remote-attachment-0').text()).toContain('2 KB');
    await file.trigger('click');
    expect(wrapper.emitted('download')).toEqual([
      [message.remote_attachments[1]],
    ]);

    await wrapper.setProps({ downloadingIndex: 2 });
    expect(find(wrapper, 'remote-attachment-0').element.disabled).toBe(true);
  });

  it('hides the answers when the email cannot be answered', async () => {
    const wrapper = mountCard({ message });
    expect(find(wrapper, 'message-reply').exists()).toBe(true);

    await wrapper.setProps({ repliable: false });
    expect(find(wrapper, 'message-reply').exists()).toBe(false);
    expect(find(wrapper, 'message-more').exists()).toBe(false);
  });
});
