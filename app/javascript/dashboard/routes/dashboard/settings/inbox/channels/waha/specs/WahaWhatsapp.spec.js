import { flushPromises, mount } from '@vue/test-utils';
import { useStore } from 'vuex';
import { useRouter } from 'vue-router';
import WahaWhatsapp from '../WahaWhatsapp.vue';

vi.mock('vuex');
vi.mock('vue-router');
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const InputStub = {
  props: ['modelValue', 'label', 'message', 'messageType'],
  emits: ['update:modelValue', 'blur'],
  template:
    '<label><input :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" /><span class="message" :data-type="messageType">{{ message }}</span></label>',
};
const ButtonStub = {
  props: ['label', 'type'],
  emits: ['click'],
  template:
    '<button v-bind="$attrs" :type="type || \'button\'" @click="$emit(\'click\')">{{ label }}</button>',
};
const WahaConnectionStub = {
  name: 'WahaConnection',
  props: { inboxId: Number, phoneNumber: String, autoStart: Boolean },
  emits: ['connected'],
  template: '<div data-test-id="waha-connection" />',
};

describe('WahaWhatsapp', () => {
  const dispatch = vi.fn();
  const replace = vi.fn();

  const mountForm = () =>
    mount(WahaWhatsapp, {
      global: {
        stubs: {
          Input: InputStub,
          Button: ButtonStub,
          WahaConnection: WahaConnectionStub,
        },
      },
    });

  const fill = async (wrapper, name, phone) => {
    const inputs = wrapper.findAll('input');
    await inputs[0].setValue(name);
    await inputs[1].setValue(phone);
  };

  beforeEach(() => {
    dispatch.mockReset();
    replace.mockReset();
    useStore.mockReturnValue({
      dispatch,
      getters: { 'inboxes/getUIFlags': { isCreating: false } },
    });
    useRouter.mockReturnValue({ replace });
  });

  it('does not create the inbox with a phone outside E.164', async () => {
    const wrapper = mountForm();
    await fill(wrapper, 'WhatsApp Loja', '11988887777');

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(dispatch).not.toHaveBeenCalled();
    expect(wrapper.findAll('.message')[1].attributes('data-type')).toBe(
      'error'
    );
  });

  it('creates a WAHA inbox, shows the connection step and moves on to agents', async () => {
    dispatch.mockResolvedValue({ id: 42 });
    const wrapper = mountForm();
    await fill(wrapper, ' WhatsApp Loja ', '+5511988887777');

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/createChannel', {
      name: 'WhatsApp Loja',
      channel: {
        type: 'whatsapp',
        provider: 'waha',
        phone_number: '+5511988887777',
      },
    });
    const connection = wrapper.findComponent(WahaConnectionStub);
    expect(connection.props()).toEqual({
      inboxId: 42,
      phoneNumber: '+5511988887777',
      autoStart: true,
    });

    await wrapper.find('[data-test-id="waha-continue"]').trigger('click');
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_add_agents',
      params: { page: 'new', inbox_id: 42 },
    });
  });
});
