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

  const mountForm = (props = {}) =>
    mount(WahaWhatsapp, {
      props,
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

  it('creates an Evolution API inbox without instance fields', async () => {
    dispatch.mockResolvedValue({ id: 7 });
    const wrapper = mountForm({ provider: 'evolution' });

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.WHATSAPP_QR.DESCRIPTION.EVOLUTION'
    );
    expect(wrapper.findAll('input')).toHaveLength(2);
    await fill(wrapper, 'Evolution Loja', '+5511900000001');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/createChannel', {
      name: 'Evolution Loja',
      channel: {
        type: 'whatsapp',
        provider: 'evolution',
        phone_number: '+5511900000001',
      },
    });
    expect(wrapper.findComponent(WahaConnectionStub).props('inboxId')).toBe(7);
  });

  describe('Z-API', () => {
    const fillInstance = async (wrapper, id, token) => {
      const inputs = wrapper.findAll('input');
      await inputs[2].setValue(id);
      await inputs[3].setValue(token);
    };

    it('asks for the instance ID and token before creating the inbox', async () => {
      const wrapper = mountForm({ provider: 'zapi' });
      expect(wrapper.findAll('input')).toHaveLength(4);
      await fill(wrapper, 'Z-API Loja', '+5511900000002');

      await wrapper.find('form').trigger('submit');
      await flushPromises();

      expect(dispatch).not.toHaveBeenCalled();
      const messages = wrapper.findAll('.message');
      expect(messages[2].attributes('data-type')).toBe('error');
      expect(messages[2].text()).toBe(
        'INBOX_MGMT.WHATSAPP_QR.INSTANCE_ID.ERROR'
      );
      expect(messages[3].attributes('data-type')).toBe('error');
    });

    it('refuses an instance ID with characters the server does not accept', async () => {
      const wrapper = mountForm({ provider: 'zapi' });
      await fill(wrapper, 'Z-API Loja', '+5511900000002');
      await fillInstance(wrapper, 'bad id/../x', 'FAKEINSTANCETOKEN001');

      await wrapper.find('form').trigger('submit');
      await flushPromises();

      expect(dispatch).not.toHaveBeenCalled();
      expect(wrapper.findAll('.message')[2].attributes('data-type')).toBe(
        'error'
      );
    });

    it('sends the instance with the inbox and clears the token afterwards', async () => {
      dispatch.mockResolvedValue({ id: 9 });
      const wrapper = mountForm({ provider: 'zapi' });
      await fill(wrapper, 'Z-API Loja', '+5511900000002');
      await fillInstance(wrapper, ' FAKEINSTANCE0001 ', 'FAKEINSTANCETOKEN001');

      await wrapper.find('form').trigger('submit');
      await flushPromises();

      expect(dispatch).toHaveBeenCalledWith('inboxes/createChannel', {
        name: 'Z-API Loja',
        channel: {
          type: 'whatsapp',
          provider: 'zapi',
          phone_number: '+5511900000002',
          provider_config: {
            instance_id: 'FAKEINSTANCE0001',
            instance_token: 'FAKEINSTANCETOKEN001',
          },
        },
      });
      expect(wrapper.vm.instanceToken).toBe('');
    });

    it('shows the server message when the inbox is refused', async () => {
      const { useAlert } = await import('dashboard/composables');
      dispatch.mockRejectedValue(new Error('Z-API is not configured'));
      const wrapper = mountForm({ provider: 'zapi' });
      await fill(wrapper, 'Z-API Loja', '+5511900000002');
      await fillInstance(wrapper, 'FAKEINSTANCE0001', 'FAKEINSTANCETOKEN001');

      await wrapper.find('form').trigger('submit');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith('Z-API is not configured');
      expect(wrapper.findComponent(WahaConnectionStub).exists()).toBe(false);
    });
  });
});
