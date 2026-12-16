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
});
