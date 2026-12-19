import { flushPromises, mount } from '@vue/test-utils';
import { computed, ref } from 'vue';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import MessageExtras from './MessageExtras.vue';

const mocks = vi.hoisted(() => ({ inboxes: null }));

vi.mock('dashboard/api/crmChatbots', () => ({
  default: { uploadMedia: vi.fn() },
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => mocks.inboxes,
}));

const TemplateInput = {
  name: 'AutomationActionWhatsAppTemplateInput',
  props: ['modelValue'],
  emits: ['update:modelValue'],
  template: '<div data-test="template-input" />',
};

const mountExtras = (block, inboxes = []) => {
  mocks.inboxes = ref(inboxes);
  const current = ref({ id: 'b1', type: 'message', text: 'Oi', ...block });
  const editor = {
    chatbotId: ref(7),
    selectedBlock: computed(() => current.value),
    update: vi.fn((id, changes) => {
      current.value = { ...current.value, ...changes };
    }),
  };
  const wrapper = mount(MessageExtras, {
    global: {
      provide: { chatbotEditor: editor },
      stubs: { AutomationActionWhatsAppTemplateInput: TemplateInput },
    },
  });
  return { wrapper, editor };
};

const choose = async (wrapper, file) => {
  const input = wrapper.get('[data-test="media-input"]');
  Object.defineProperty(input.element, 'files', {
    value: [file],
    configurable: true,
  });
  await input.trigger('change');
  await flushPromises();
};

describe('MessageExtras', () => {
  beforeEach(() => vi.clearAllMocks());

  it('uploads a file to the chatbot and keeps it in the block', async () => {
    const media = { blob_id: 9, file_type: 'image', name: 'menu.png' };
    CrmChatbotsAPI.uploadMedia.mockResolvedValue({ data: media });
    const { wrapper, editor } = mountExtras();
    const file = new File(['x'], 'menu.png', { type: 'image/png' });

    await choose(wrapper, file);

    expect(CrmChatbotsAPI.uploadMedia).toHaveBeenCalledWith(7, file);
    expect(editor.update).toHaveBeenCalledWith('b1', { media });
    expect(wrapper.get('[data-test="media-name"]').text()).toBe('menu.png');

    await wrapper.get('[data-test="media-remove"]').trigger('click');
    expect(editor.update).toHaveBeenLastCalledWith('b1', { media: null });
  });

  it('shows why the server refused the file', async () => {
    CrmChatbotsAPI.uploadMedia.mockRejectedValue({
      response: { data: { message: 'O arquivo pode ter até 5 MB.' } },
    });
    const { wrapper, editor } = mountExtras();

    await choose(wrapper, new File(['x'], 'big.png', { type: 'image/png' }));

    expect(wrapper.get('[data-test="media-error"]').text()).toBe(
      'O arquivo pode ter até 5 MB.'
    );
    expect(editor.update).not.toHaveBeenCalled();
  });

  it('offers the template only with a WhatsApp inbox', async () => {
    expect(
      mountExtras().wrapper.find('[data-test="message-template"]').exists()
    ).toBe(false);

    const { wrapper, editor } = mountExtras({}, [{ id: 3, name: 'Loja' }]);
    await wrapper.get('[data-test="template-add"]').trigger('click');

    expect(editor.update).toHaveBeenCalledWith('b1', {
      whatsapp_template: { inbox_id: 3 },
    });
    expect(wrapper.find('[data-test="template-input"]').exists()).toBe(true);

    await wrapper.get('[data-test="template-remove"]').trigger('click');
    expect(editor.update).toHaveBeenLastCalledWith('b1', {
      whatsapp_template: null,
    });
  });

  it('keeps a template already chosen when the inbox is gone', () => {
    const { wrapper } = mountExtras({ whatsapp_template: { inbox_id: 3 } });
    expect(wrapper.find('[data-test="template-input"]').exists()).toBe(true);
  });
});
