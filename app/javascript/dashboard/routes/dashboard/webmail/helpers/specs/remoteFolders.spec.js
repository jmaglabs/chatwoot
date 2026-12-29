import {
  buildRemoteRow,
  remoteFolderCount,
  remoteFolderIcon,
  remoteFolderIndent,
  remoteFolderName,
} from '../remoteFolders';

const t = key => key;

const message = {
  id: '9-31',
  subject: 'Proposta',
  from: { name: 'Ana', email: 'ana@exemplo.com' },
  to: [
    { name: null, email: 'bia@exemplo.com' },
    { name: 'Caio', email: 'caio@exemplo.com' },
  ],
  date: 1765900000,
  unread: true,
  has_attachments: true,
};

describe('folders of the provider', () => {
  it('translates the special folders and keeps the other names', () => {
    const own = { role: null, name: '📁 Orçamentos' };

    expect(remoteFolderName({ role: 'junk', name: 'Junk' }, t)).toBe(
      'WEBMAIL.REMOTE.ROLES.JUNK'
    );
    expect(remoteFolderName(own, t)).toBe('📁 Orçamentos');
    expect(remoteFolderName(null, t)).toBe('');
    expect(remoteFolderIcon(own)).toBe('i-lucide-folder');
  });

  it('counts the unread emails, and every draft', () => {
    const counts = { unread_count: 1, total_count: 8 };

    expect(remoteFolderCount({ role: null, ...counts })).toBe(1);
    expect(remoteFolderCount({ role: 'drafts', ...counts })).toBe(8);
    expect(remoteFolderCount({ role: null, unread_count: null })).toBe(0);
  });

  it('stops indenting very deep folders', () => {
    expect(remoteFolderIndent({ level: 0 })).toBe('0.5rem');
    expect(remoteFolderIndent({ level: 1 })).toBe('1.25rem');
    expect(remoteFolderIndent({ level: 9 })).toBe(
      remoteFolderIndent({ level: 4 })
    );
  });

  it('builds a row with the sender', () => {
    expect(buildRemoteRow(message)).toMatchObject({
      id: '9-31',
      correspondentName: 'Ana',
      correspondentEmail: 'ana@exemplo.com',
      isRecipient: false,
      subject: 'Proposta',
      unread: true,
      hasAttachments: true,
    });
  });

  it('shows who the email was written to in the sent folder', () => {
    expect(buildRemoteRow(message, { folder: { role: 'sent' } })).toMatchObject(
      {
        correspondentName: 'bia@exemplo.com, Caio',
        isRecipient: true,
      }
    );
  });

  it('survives an email without sender', () => {
    expect(buildRemoteRow({ ...message, from: null })).toMatchObject({
      correspondentName: '',
      correspondentEmail: '',
    });
  });
});
