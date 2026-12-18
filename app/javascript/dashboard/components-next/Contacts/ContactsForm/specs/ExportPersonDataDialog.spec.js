import { flushPromises, mount } from '@vue/test-utils';
import DataExportsAPI from 'dashboard/api/dataExports';
import ExportPersonDataDialog from '../ExportPersonDataDialog.vue';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));
vi.mock('dashboard/api/dataExports', () => ({ default: { create: vi.fn() } }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, values) => (values?.count ? `${key}: ${values.count}` : key),
  }),
}));

const close = vi.fn();
const mountDialog = () => {
  const wrapper = mount(ExportPersonDataDialog, {
    props: { contactId: 12 },
    global: {
      stubs: {
        Dialog: {
          emits: ['confirm'],
          methods: { open() {}, close },
          template:
            '<section><slot /><button @click="$emit(\'confirm\')" /></section>',
        },
      },
    },
  });
  wrapper.vm.open();
  return wrapper;
};

describe('ExportPersonDataDialog', () => {
  beforeEach(() => vi.clearAllMocks());

  it('queues the export with the internal notes and opens its page', async () => {
    DataExportsAPI.create.mockResolvedValue({ data: { id: 33 } });
    const wrapper = mountDialog();
    await wrapper.get('button').trigger('click');
    await flushPromises();

    expect(DataExportsAPI.create).toHaveBeenCalledWith({
      data_type: 'person',
      contact_id: 12,
      include_internal: true,
      time_zone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    });
    expect(close).toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith({
      name: 'settings_data_export_show',
      params: { accountId: 1, dataExportId: 33 },
    });
  });

  it('leaves the internal notes out when unchecked and checks them again on reopen', async () => {
    DataExportsAPI.create.mockResolvedValue({ data: { id: 33 } });
    const wrapper = mountDialog();
    await wrapper.get('input[type=checkbox]').setValue(false);
    await wrapper.get('button').trigger('click');
    await flushPromises();
    expect(DataExportsAPI.create.mock.calls[0][0].include_internal).toBe(false);

    wrapper.vm.open();
    await flushPromises();
    expect(wrapper.get('input[type=checkbox]').element.checked).toBe(true);
  });

  it('sends one request while the first is still running', async () => {
    DataExportsAPI.create.mockReturnValue(new Promise(() => {}));
    const wrapper = mountDialog();
    await wrapper.get('button').trigger('click');
    await wrapper.get('button').trigger('click');
    expect(DataExportsAPI.create).toHaveBeenCalledTimes(1);
  });

  it('stays open and explains when every export slot is in use', async () => {
    DataExportsAPI.create.mockRejectedValue({
      response: {
        data: {
          code: 'export_limit_reached',
          capacity: { limit: 2, in_use: 2 },
        },
      },
    });
    const wrapper = mountDialog();
    await wrapper.get('button').trigger('click');
    await flushPromises();

    expect(wrapper.get('[role=alert]').text()).toBe(
      'CONVERSATION_EXPORT.LIMIT: 2'
    );
    expect(close).not.toHaveBeenCalled();
    expect(push).not.toHaveBeenCalled();
  });
});
