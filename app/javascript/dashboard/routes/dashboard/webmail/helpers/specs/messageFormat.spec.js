import {
  buildMessageBody,
  buildNoteHtml,
  formatAddressList,
  isFailedMessage,
  isPrivateNote,
  messageRecipients,
  messageSender,
  messageSummary,
  splitAttachments,
} from '../messageFormat';

const thread = {
  inbox_name: 'Suporte',
  inbox_email: 'suporte@acme.com',
  contact: { name: 'Ana', email: 'ana@cliente.com', thumbnail: 'ana.png' },
};

describe('webmail message helpers', () => {
  describe('buildMessageBody', () => {
    it('prefers the html part of incoming emails', () => {
      const body = buildMessageBody({
        message_type: 0,
        content: 'Oi',
        content_attributes: {
          email: {
            html_content: { full: '<p>Oi <b>time</b></p>' },
            text_content: { full: 'Oi time' },
          },
        },
      });

      expect(body.html).toBe('<p>Oi <b>time</b></p>');
      expect(body.text).toBe('Oi time');
      expect(body.formattedHtml).toBe('');
      expect(body.hasHtml).toBe(true);
    });

    it('turns the plain text part into safe html', () => {
      const body = buildMessageBody({
        message_type: 0,
        content_attributes: {
          email: { text_content: { full: 'linha 1\nse x < 5' } },
        },
      });

      expect(body.html).toBe('linha 1<br>se x &lt; 5');
      expect(body.hasHtml).toBe(false);
    });

    it('renders markdown of replies written in Chatwoot', () => {
      const body = buildMessageBody({
        message_type: 1,
        content: 'Olá **Ana**',
        content_attributes: { forwarded_message_id: 12 },
      });

      expect(body.formattedHtml).toContain('<strong>Ana</strong>');
      expect(body.isForwarded).toBe(true);
    });
  });

  it('renders internal notes as markdown', () => {
    expect(buildNoteHtml({ content: 'Ligar *amanhã*' })).toContain(
      '<em>amanhã</em>'
    );
  });

  it('summarizes collapsed messages in one line', () => {
    expect(messageSummary({ content: 'Oi\n\n  tudo   bem?' })).toBe(
      'Oi tudo bem?'
    );
    expect(
      messageSummary({
        content_attributes: { email: { text_content: { reply: 'Resposta' } } },
      })
    ).toBe('Resposta');
    expect(messageSummary({ content: 'a'.repeat(300) })).toHaveLength(120);
  });

  describe('messageSender', () => {
    it('uses the email sender of incoming messages', () => {
      expect(
        messageSender(
          {
            message_type: 0,
            sender: { name: 'Ana Souza' },
            content_attributes: { email: { from: ['ana.souza@cliente.com'] } },
          },
          thread
        )
      ).toEqual({
        name: 'Ana Souza',
        email: 'ana.souza@cliente.com',
        avatarUrl: 'ana.png',
      });
    });

    it('uses the agent and the inbox address of replies', () => {
      expect(
        messageSender(
          {
            message_type: 1,
            sender: { available_name: 'Bia', thumbnail: 'bia.png' },
          },
          thread
        )
      ).toEqual({
        name: 'Bia',
        email: 'suporte@acme.com',
        avatarUrl: 'bia.png',
      });
    });

    it('hides the address of internal notes', () => {
      expect(
        messageSender({ private: true, sender: { name: 'Bia' } }, thread).email
      ).toBe('');
    });
  });

  describe('messageRecipients', () => {
    it('reads to and cc of incoming emails', () => {
      expect(
        messageRecipients(
          {
            message_type: 0,
            content_attributes: {
              email: { to: ['suporte@acme.com'], cc: ['chefe@cliente.com'] },
            },
          },
          thread
        )
      ).toEqual({
        to: ['suporte@acme.com'],
        cc: ['chefe@cliente.com'],
        bcc: [],
      });
    });

    it('reads the recipients chosen for replies', () => {
      expect(
        messageRecipients(
          {
            message_type: 1,
            content_attributes: {
              to_emails: 'ana@cliente.com, beto@cliente.com',
              bcc_emails: ['auditoria@acme.com'],
            },
          },
          thread
        )
      ).toEqual({
        to: ['ana@cliente.com', 'beto@cliente.com'],
        cc: [],
        bcc: ['auditoria@acme.com'],
      });
    });

    it('falls back to the contact for replies without recipients', () => {
      expect(messageRecipients({ message_type: 1 }, thread).to).toEqual([
        'ana@cliente.com',
      ]);
    });
  });

  it('calls our own address "me"', () => {
    expect(
      formatAddressList(['Suporte@Acme.com', 'beto@cliente.com'], {
        ownEmails: ['suporte@acme.com'],
        meLabel: 'mim',
      })
    ).toBe('mim, beto@cliente.com');
  });

  it('splits image attachments from files', () => {
    const { images, files } = splitAttachments([
      {
        id: 1,
        file_type: 'image',
        data_url: 'https://x.test/foto.png',
        thumb_url: 'https://x.test/thumb.png',
      },
      {
        id: 2,
        file_type: 'file',
        data_url: 'https://x.test/Nota%20Fiscal.pdf',
      },
    ]);

    expect(images).toEqual([
      {
        id: 1,
        name: 'foto.png',
        url: 'https://x.test/foto.png',
        thumbUrl: 'https://x.test/thumb.png',
        isImage: true,
      },
    ]);
    expect(files[0]).toMatchObject({ id: 2, name: 'Nota Fiscal.pdf' });
    expect(splitAttachments(null)).toEqual({ images: [], files: [] });
  });

  it('flags internal notes and failed messages', () => {
    expect(isPrivateNote({ private: true })).toBe(true);
    expect(isPrivateNote({ private: false })).toBe(false);
    expect(isFailedMessage({ status: 'failed' })).toBe(true);
    expect(isFailedMessage({ status: 'sent' })).toBe(false);
  });
});
