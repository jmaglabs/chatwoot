import { nextTick } from 'vue';
import { flushPromises, shallowMount } from '@vue/test-utils';
import ContactsForm from '../ContactsForm.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    currentAccount: { value: { id: 1 } },
    isCloudFeatureEnabled: () => false,
  }),
}));

const DropdownMenu = {
  name: 'DropdownMenu',
  props: ['menuItems'],
  emits: ['action'],
  template: '<ul />',
};

const contact = {
  id: 9,
  name: 'Contato Fictício',
  additionalAttributes: { socialProfiles: { instagram: 'perfil.ficticio' } },
};

const mountForm = (props = {}) =>
  shallowMount(ContactsForm, {
    props: { contactData: contact, ...props },
    attachTo: document.body,
    global: {
      directives: { onClickOutside: {} },
      stubs: {
        Button: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
        DropdownMenu,
      },
    },
  });

const socialInputs = wrapper =>
  wrapper.findAll('[data-testid="contact-social-profiles"] input');

describe('ContactsForm · social networks', () => {
  it('shows only the filled networks on the contact page', () => {
    const wrapper = mountForm({ isDetailsView: true });
    const inputs = socialInputs(wrapper);

    expect(inputs).toHaveLength(1);
    expect(inputs[0].element.value).toBe('perfil.ficticio');
  });

  it('adds a network from the "+ Social network" menu and focuses it', async () => {
    const wrapper = mountForm({ isDetailsView: true });
    await wrapper.find('[data-testid="add-social-profile"]').trigger('click');
    const menu = wrapper.findComponent({ name: 'DropdownMenu' });

    expect(menu.props('menuItems').map(item => item.label)).toEqual([
      'LinkedIn',
      'Facebook',
      'WhatsApp',
      'Telegram',
      'TikTok',
      'X (Twitter)',
      'GitHub',
    ]);

    menu.vm.$emit('action', { value: 'LINKEDIN' });
    await nextTick();
    await nextTick();

    const inputs = socialInputs(wrapper);
    expect(inputs).toHaveLength(2);
    expect(inputs[0].attributes('placeholder')).toBe(
      'CONTACTS_LAYOUT.CARD.SOCIAL_MEDIA.FORM.LINKEDIN.PLACEHOLDER'
    );
    expect(document.activeElement).toBe(inputs[0].element);
    wrapper.unmount();
  });

  it('keeps all eight networks in the other forms', () => {
    const wrapper = mountForm();

    expect(socialInputs(wrapper)).toHaveLength(8);
    expect(wrapper.find('[data-testid="add-social-profile"]').exists()).toBe(
      false
    );
  });
});

describe('ContactsForm · contact names', () => {
  const named = {
    ...contact,
    internalName: '[TESTE] Cliente VIP',
    whatsappName: '.perfil Fictício',
  };

  it('edits the internal name and only shows the WhatsApp name', async () => {
    const wrapper = mountForm({ contactData: named, isDetailsView: true });
    const internal = wrapper.findComponent(
      '[data-testid="contact-internal-name"]'
    );
    const whatsapp = wrapper.findComponent(
      '[data-testid="contact-whatsapp-name"]'
    );

    expect(internal.props('modelValue')).toBe('[TESTE] Cliente VIP');
    expect(whatsapp.props('modelValue')).toBe('.perfil Fictício');
    expect(whatsapp.props('disabled')).toBe(true);

    internal.vm.$emit('update:modelValue', 'Outro nome');
    await flushPromises();
    const updates = wrapper.emitted('update') || [];
    const last = updates[updates.length - 1]?.[0] || {};
    expect(last.internalName).toBe('Outro nome');
    expect(last).not.toHaveProperty('whatsappName');
    wrapper.unmount();
  });

  it('edits the whole name in one field, without a last name', async () => {
    const wrapper = mountForm({
      contactData: { ...contact, name: 'Pessoa de Exemplo Fictícia' },
      isDetailsView: true,
    });
    const name = wrapper.findComponent('[data-testid="contact-name"]');

    expect(name.props('modelValue')).toBe('Pessoa de Exemplo Fictícia');
    expect(wrapper.html()).not.toContain('LAST_NAME');

    name.vm.$emit('update:modelValue', 'Outra Pessoa ');
    await flushPromises();
    expect(wrapper.emitted('update').at(-1)[0].name).toBe('Outra Pessoa');
    expect(wrapper.emitted('update').at(-1)[0]).not.toHaveProperty('lastName');
    // The space stays while the person goes on typing.
    expect(name.props('modelValue')).toBe('Outra Pessoa ');
    wrapper.unmount();
  });

  it('does not save a contact without a name', async () => {
    const wrapper = mountForm({ isDetailsView: true });
    wrapper
      .findComponent('[data-testid="contact-name"]')
      .vm.$emit('update:modelValue', ' ');
    await flushPromises();

    expect(wrapper.emitted('update')).toBeUndefined();
    expect(wrapper.vm.isFormInvalid).toBe(true);
    wrapper.unmount();
  });

  it('hides the WhatsApp name when the person never set one', () => {
    const wrapper = mountForm({ isDetailsView: true });

    expect(wrapper.find('[data-testid="contact-whatsapp-name"]').exists()).toBe(
      false
    );
    wrapper.unmount();
  });
});
