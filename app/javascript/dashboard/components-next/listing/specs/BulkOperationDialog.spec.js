import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import BulkOperationsAPI from 'dashboard/api/bulkOperations';
import BulkOperationDialog from '../BulkOperationDialog.vue';

withFullI18n();
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const operation = attributes => ({
  data: {
    id: 'op',
    action_name: 'delete',
    finished: false,
    total: 2,
    processed: 0,
    succeeded: 0,
    failure_counts: {},
    failures: [],
    ...attributes,
  },
});

describe('BulkOperationDialog', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
    HTMLDialogElement.prototype.showModal = vi.fn();
    HTMLDialogElement.prototype.close = vi.fn();
    wrapper = mount(BulkOperationDialog, {
      props: { type: 'Contact' },
      global: {
        stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
      },
    });
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  const selectionOf = (count, conversations = 0) =>
    vi.spyOn(BulkOperationsAPI, 'select').mockResolvedValue({
      data: { id: 'sel', count, conversations_count: conversations },
    });
  const confirmButton = () => wrapper.find('button[type="submit"]');

  it('says how many contacts and conversations are lost before deleting', async () => {
    const select = selectionOf(2, 5);
    const create = vi.spyOn(BulkOperationsAPI, 'create');
    await wrapper.vm.start({ action: 'delete', ids: [1, 2] });
    await flushPromises();

    expect(select).toHaveBeenCalledWith({
      type: 'Contact',
      ids: [1, 2],
      filters: undefined,
    });
    expect(wrapper.text()).toContain('2 contacts');
    expect(wrapper.text()).toContain('5 conversations');
    expect(wrapper.find('input').exists()).toBe(false);
    expect(create).not.toHaveBeenCalled();
  });

  it.each([
    ['more than 20 items', 21, { ids: [1] }],
    ['everything in the filter', 2, { filters: { situation: 'inactive' } }],
  ])('asks to type the quantity for %s', async (_, count, target) => {
    selectionOf(count);
    const create = vi
      .spyOn(BulkOperationsAPI, 'create')
      .mockResolvedValue(operation({ total: count }));
    await wrapper.vm.start({ action: 'delete', ...target });
    await flushPromises();

    expect(confirmButton().attributes('disabled')).toBeDefined();
    await wrapper.get('input').setValue(String(count + 1));
    await wrapper.get('form').trigger('submit');
    expect(create).not.toHaveBeenCalled();

    await wrapper.get('input').setValue(String(count));
    await wrapper.get('form').trigger('submit');
    await flushPromises();
    expect(create).toHaveBeenCalledWith({
      selection_id: 'sel',
      action_name: 'delete',
      confirm_count: count,
    });
    expect(wrapper.emitted('accepted')).toHaveLength(1);
  });

  it.each([
    ['the server no longer knows the action', { response: { status: 404 } }, 1],
    ['no answer arrives for a long time', new Error('offline'), 20],
  ])('gives up and refreshes the list when %s', async (_, error, calls) => {
    selectionOf(2);
    vi.spyOn(BulkOperationsAPI, 'create').mockResolvedValue(operation());
    const show = vi.spyOn(BulkOperationsAPI, 'show').mockRejectedValue(error);
    await wrapper.vm.start({ action: 'delete', ids: [1, 2] });
    await flushPromises();
    await wrapper.get('form').trigger('submit');
    await vi.advanceTimersByTimeAsync(120000);

    expect(show).toHaveBeenCalledTimes(calls);
    expect(wrapper.vm.isBusy).toBe(false);
    expect(wrapper.emitted('finished')).toHaveLength(1);
    expect(useAlert).toHaveBeenCalledWith(
      expect.stringContaining('Check the list')
    );
  });

  it('follows the action and explains what was not deleted and why', async () => {
    selectionOf(3);
    vi.spyOn(BulkOperationsAPI, 'create').mockResolvedValue(
      operation({ total: 3 })
    );
    const show = vi
      .spyOn(BulkOperationsAPI, 'show')
      .mockRejectedValueOnce(new Error('offline'))
      .mockResolvedValueOnce(operation({ total: 3, processed: 1 }))
      .mockResolvedValue(
        operation({
          total: 3,
          processed: 3,
          succeeded: 1,
          finished: true,
          failure_counts: { online: 1, error: 1 },
          failures: [
            { id: 2, name: 'Bia', reason: 'online' },
            { id: 3, name: 'Caio', reason: 'error' },
          ],
        })
      );
    await wrapper.vm.start({ action: 'delete', ids: [1, 2, 3] });
    await flushPromises();
    await wrapper.get('form').trigger('submit');
    await vi.advanceTimersByTimeAsync(10000);

    expect(show).toHaveBeenCalledTimes(3);
    expect(wrapper.text()).toContain('1 contact deleted');
    expect(wrapper.text()).toContain('Bia');
    expect(wrapper.text()).toContain('Caio');
    expect(wrapper.text()).toContain('online');
    expect(wrapper.emitted('finished')).toHaveLength(1);
  });

  it('runs labels on marked rows without a confirmation', async () => {
    selectionOf(2);
    const create = vi.spyOn(BulkOperationsAPI, 'create').mockResolvedValue(
      operation({
        action_name: 'add_labels',
        finished: true,
        processed: 2,
        succeeded: 2,
      })
    );
    await wrapper.vm.start({
      action: 'add_labels',
      labels: ['vip'],
      ids: [1, 2],
    });
    await flushPromises();

    expect(create.mock.calls[0][0]).toMatchObject({
      action_name: 'add_labels',
      labels: ['vip'],
    });
    expect(HTMLDialogElement.prototype.showModal).not.toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith(expect.stringContaining('2'));
  });

  it('explains a refused action', async () => {
    selectionOf(2);
    vi.spyOn(BulkOperationsAPI, 'create').mockRejectedValue({
      response: { status: 401, data: {} },
    });
    await wrapper.vm.start({ action: 'delete', ids: [1, 2] });
    await flushPromises();
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledTimes(1);
    expect(wrapper.vm.isBusy).toBe(false);
    expect(wrapper.emitted('finished')).toBeUndefined();
  });
});
