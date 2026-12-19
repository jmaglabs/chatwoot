import { nextTick } from 'vue';
import { shallowMount } from '@vue/test-utils';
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
