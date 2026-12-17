import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import ConversationExportsAPI from 'dashboard/api/conversationExports';
import ExportConversationDialog from '../ExportConversationDialog.vue';

const dialogMethods = vi.hoisted(() => ({ open: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/conversationExports', () => ({
  default: { create: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'confirmButtonLabel', 'cancelButtonLabel', 'isLoading'],
    emits: ['confirm', 'close'],
    template:
      '<div><slot /><button data-confirm @click="$emit(\'confirm\')" /></div>',
    methods: dialogMethods,
  },
}));

withFullI18n('en');

const renderDialog = () =>
  mount(ExportConversationDialog, { props: { conversationId: 42 } });

const confirm = async wrapper => {
  await wrapper.get('[data-confirm]').trigger('click');
  await flushPromises();
};

describe('Export conversation (PDF) dialog', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    ConversationExportsAPI.create.mockResolvedValue({
      data: { id: 7, status: 'pending' },
    });
  });

  it('exports the whole conversation without private notes by default', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open();
    await confirm(wrapper);

    expect(ConversationExportsAPI.create).toHaveBeenCalledWith(42, {
      include_private: false,
      time_zone: expect.any(String),
    });
    expect(dialogMethods.close).toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith(
      expect.stringContaining('Generating the PDF')
    );
    expect(wrapper.emitted('created')[0]).toEqual([
      { id: 7, status: 'pending' },
    ]);
  });

  it('sends the chosen period and the private notes option', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open();
    await wrapper.find('input[value="period"]').setValue(true);
    const [since, until] = wrapper.findAll('input[type="datetime-local"]');
    await since.setValue('2026-01-10T09:00');
    await until.setValue('2026-01-11T18:30');
    await wrapper.find('input[type="checkbox"]').setValue(true);
    await confirm(wrapper);

    expect(ConversationExportsAPI.create).toHaveBeenCalledWith(42, {
      include_private: true,
      time_zone: expect.any(String),
      since: new Date('2026-01-10T09:00').toISOString(),
      until: new Date('2026-01-11T18:30').toISOString(),
    });
  });

  it('refuses a period that ends before it starts', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open();
    await wrapper.find('input[value="period"]').setValue(true);
    const [since, until] = wrapper.findAll('input[type="datetime-local"]');
    await since.setValue('2026-01-11T09:00');
    await until.setValue('2026-01-10T09:00');
    await confirm(wrapper);

    expect(ConversationExportsAPI.create).not.toHaveBeenCalled();
    expect(wrapper.get('[role="alert"]').text()).toBe(
      'The start date must be before the end date.'
    );
  });

  it('asks for a date when the period is empty', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open();
    await wrapper.find('input[value="period"]').setValue(true);
    await confirm(wrapper);

    expect(ConversationExportsAPI.create).not.toHaveBeenCalled();
    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Fill in at least one date of the period.'
    );
  });

  it('shows the server error and keeps the dialog open', async () => {
    ConversationExportsAPI.create.mockRejectedValue({
      response: { data: { error: 'Invalid date' } },
    });
    const wrapper = renderDialog();
    wrapper.vm.open();
    await confirm(wrapper);

    expect(wrapper.get('[role="alert"]').text()).toBe('Invalid date');
    expect(dialogMethods.close).not.toHaveBeenCalled();
  });
});
