import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import SendModal from '../SendModal.vue';

const { alert, close } = vi.hoisted(() => ({ alert: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/whatsappFlows', () => ({
  default: { getForConversation: vi.fn(), send: vi.fn() },
}));

withFullI18n();

const FLOWS = [
  {
    id: 7,
    name: 'Cadastro',
    screens: [
      { id: 'WELCOME', title: 'Boas-vindas' },
      { id: 'DETAILS', title: 'Dados' },
    ],
  },
];

const DialogStub = {
  name: 'Dialog',
  props: ['showConfirmButton', 'disableConfirmButton'],
  emits: ['confirm'],
  methods: { open: vi.fn(), close },
  template:
    '<div><slot /><button v-if="showConfirmButton" data-test-id="confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">send</button></div>',
};

const mountModal = async () => {
  const wrapper = mount(SendModal, {
    props: { conversationId: 12 },
    global: {
      stubs: {
        Dialog: DialogStub,
        NextButton: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

describe('WhatsApp Flow SendModal', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('sends the chosen Flow with its first screen and initial data', async () => {
    WhatsappFlowsAPI.getForConversation.mockResolvedValue({
      data: { can_reply: true, payload: FLOWS },
    });
    WhatsappFlowsAPI.send.mockResolvedValue({ data: { id: 1 } });
    const wrapper = await mountModal();

    const flowSelect = wrapper.find('[data-test-id="flow-select"] select');
    expect(flowSelect.element.value).toBe('');
    expect(
      wrapper.find('[data-test-id="confirm"]').attributes('disabled')
    ).toBeDefined();

    await flowSelect.setValue(7);
    const selects = wrapper.findAll('select');
    expect(selects[1].element.value).toBe('');
    await selects[1].setValue('DETAILS');
    await wrapper.find('[data-test-id="flow-body"] textarea').setValue('Olá');
    await wrapper.find('[data-test-id="flow-cta"] input').setValue('Abrir');
    await wrapper.find('[data-test-id="flow-add-data"]').trigger('click');
    const dataInputs = wrapper.findAll('[data-test-id="flow-data-row"] input');
    await dataInputs[0].setValue('nome');
    await dataInputs[1].setValue('Ana');

    await wrapper.find('[data-test-id="confirm"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.send).toHaveBeenCalledWith(12, {
      whatsapp_flow_id: 7,
      screen: 'DETAILS',
      body: 'Olá',
      cta: 'Abrir',
      data: { nome: 'Ana' },
    });
    expect(alert).toHaveBeenCalledWith('Flow sent');
    expect(close).toHaveBeenCalled();
  });

  it('points to the Flow templates when the 24-hour window is closed', async () => {
    WhatsappFlowsAPI.getForConversation.mockResolvedValue({
      data: { can_reply: false, payload: FLOWS },
    });
    const wrapper = await mountModal();

    expect(wrapper.find('[data-test-id="flow-outside-window"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-test-id="confirm"]').exists()).toBe(false);
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Choose a template with a Flow')
      .trigger('click');

    expect(wrapper.emitted('useTemplate')).toHaveLength(1);
  });

  it.each([
    ['error', { data: { error: 'Este Flow não está publicado' } }],
    ['message', { status: 422, data: { message: 'Contato na blacklist' } }],
  ])('shows the server %s when the send fails', async (key, response) => {
    WhatsappFlowsAPI.getForConversation.mockResolvedValue({
      data: { can_reply: true, payload: FLOWS },
    });
    WhatsappFlowsAPI.send.mockRejectedValue({ response });
    const wrapper = await mountModal();

    await wrapper.find('[data-test-id="flow-select"] select').setValue(7);
    await wrapper.findAll('select')[1].setValue('WELCOME');
    await wrapper.find('[data-test-id="flow-body"] textarea').setValue('Olá');
    await wrapper.find('[data-test-id="flow-cta"] input').setValue('Abrir');
    await wrapper.find('[data-test-id="confirm"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith(response.data[key]);
    expect(close).not.toHaveBeenCalled();
  });
});
