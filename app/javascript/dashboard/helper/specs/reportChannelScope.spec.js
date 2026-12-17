describe('reportChannelScope', () => {
  beforeEach(() => {
    window.localStorage.clear();
    vi.resetModules();
  });

  const load = () => import('../reportChannelScope');

  it('starts with conversation channels only', async () => {
    const { getReportChannelScope } = await load();
    expect(getReportChannelScope()).toBe('channels');
  });

  it('keeps a valid choice in this browser', async () => {
    const first = await load();
    first.setReportChannelScope('email');
    expect(first.getReportChannelScope()).toBe('email');

    vi.resetModules();
    const second = await load();
    expect(second.getReportChannelScope()).toBe('email');
  });

  it('ignores unknown values', async () => {
    window.localStorage.setItem('chatwoot_report_channel_scope', 'bogus');
    const { getReportChannelScope, setReportChannelScope } = await load();
    expect(getReportChannelScope()).toBe('channels');

    setReportChannelScope('everything');
    expect(getReportChannelScope()).toBe('channels');
  });

  it('offers only the inboxes the scope counts', async () => {
    const { inboxesForScope, setReportChannelScope } = await load();
    const inboxes = [
      { id: 1, name: 'Site', channel_type: 'Channel::WebWidget' },
      { id: 2, name: 'WhatsApp', channel_type: 'Channel::Whatsapp' },
      { id: 3, name: 'Contato', channel_type: 'Channel::Email' },
    ];
    const names = scope => inboxesForScope(inboxes, scope).map(i => i.name);

    expect(names('channels')).toEqual(['Site', 'WhatsApp']);
    expect(names('email')).toEqual(['Contato']);
    expect(names('all')).toEqual(['Site', 'WhatsApp', 'Contato']);
    setReportChannelScope('email');
    expect(inboxesForScope(inboxes).map(i => i.name)).toEqual(['Contato']);
  });
});
