import WebmailAPI from 'dashboard/api/webmail';
import { useAlert } from 'dashboard/composables';
import { useMailboxActions } from '../useMailboxActions';

vi.mock('dashboard/api/webmail', () => ({
  default: { bulkUpdate: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, count) => (typeof count === 'number' ? `${key}:${count}` : key),
  }),
}));

describe('useMailboxActions', () => {
  it('runs the bulk action and confirms it', async () => {
    WebmailAPI.bulkUpdate.mockResolvedValue({ data: {} });
    const { runAction, isRunning } = useMailboxActions();

    const result = runAction({ ids: [1, 2], action: 'archive' });
    expect(isRunning.value).toBe(true);

    expect(await result).toBe(true);
    expect(isRunning.value).toBe(false);
    expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
      ids: [1, 2],
      action: 'archive',
      labels: undefined,
    });
    expect(useAlert).toHaveBeenCalledWith('WEBMAIL.ACTION_DONE.ARCHIVE:2');
  });

  it('sends the labels of label actions', async () => {
    WebmailAPI.bulkUpdate.mockResolvedValue({ data: {} });
    const { runAction } = useMailboxActions();

    await runAction({ ids: [3], action: 'add_labels', labels: ['vip'] });

    expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
      ids: [3],
      action: 'add_labels',
      labels: ['vip'],
    });
  });

  it('can run without a confirmation', async () => {
    WebmailAPI.bulkUpdate.mockResolvedValue({ data: {} });
    const { runAction } = useMailboxActions();

    await runAction({ ids: [3], action: 'star' }, { notify: false });

    expect(useAlert).not.toHaveBeenCalled();
  });

  it('does nothing without threads or action', async () => {
    const { runAction } = useMailboxActions();

    expect(await runAction({ ids: [], action: 'trash' })).toBe(false);
    expect(await runAction({ ids: [1] })).toBe(false);
    expect(WebmailAPI.bulkUpdate).not.toHaveBeenCalled();
  });

  it('shows the validation message of the server', async () => {
    WebmailAPI.bulkUpdate.mockRejectedValue({
      response: { status: 422, data: { error: 'Etiqueta inválida' } },
    });
    const { runAction, isRunning } = useMailboxActions();

    expect(await runAction({ ids: [1], action: 'add_labels' })).toBe(false);
    expect(useAlert).toHaveBeenCalledWith('Etiqueta inválida');
    expect(isRunning.value).toBe(false);
  });

  it('shows a generic message for other failures', async () => {
    WebmailAPI.bulkUpdate.mockRejectedValue({
      response: { status: 500, data: { error: 'PG::Error' } },
    });
    const { runAction } = useMailboxActions();

    expect(await runAction({ ids: [1], action: 'trash' })).toBe(false);
    expect(useAlert).toHaveBeenCalledWith('WEBMAIL.ACTIONS.ERROR');
  });
});
