import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { isAllowed } from 'dashboard/helper/permissionsHelper';
import ContactInfo from '../ContactInfo.vue';

// What the role of the person allows. By default, the fixed Agent role.
const { role } = vi.hoisted(() => ({ role: { permissions: ['agent'] } }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission => isAllowed(permission, role.permissions),
  }),
}));

const TriggerStub = { template: '<div><slot name="trigger" /></div>' };

const buildStore = ({ companies = false } = {}) => {
  const store = createStore({
    getters: {
      'contacts/getUIFlags': () => ({}),
      'accounts/isFeatureEnabledonAccount': () => () => companies,
    },
  });
  store.dispatch = vi.fn().mockResolvedValue();
  return store;
};

// A made-up contact: no real customer data in specs.
const CONTACT = {
  id: 5,
  name: 'Maria Exemplo',
  email: '',
  phone_number: '+5500000000000',
  additional_attributes: {},
};

const mountInfo = ({
  contact = CONTACT,
  inbox = {},
  companies,
  slots = {},
} = {}) =>
  mount(ContactInfo, {
    props: { contact, inbox },
    slots,
    global: {
      plugins: [buildStore({ companies })],
      mocks: { $t: key => key, $route: { params: { accountId: '1' } } },
      stubs: {
        Avatar: { props: ['name', 'size'], template: '<div class="avatar" />' },
        ChannelIcon: {
          name: 'ChannelIcon',
          props: ['inbox'],
          template: '<span class="channel-icon" />',
        },
        ComposeConversation: TriggerStub,
        ContactMergeModal: TriggerStub,
        ContactDeleteModal: TriggerStub,
        ViewAllConversations: true,
        EditContact: true,
        SocialProfileLinks: true,
      },
    },
  });

describe('ContactInfo', () => {
  beforeEach(() => {
    role.permissions = ['agent'];
  });

  it('shows the external lookup badge right after the phone', () => {
    const wrapper = mountInfo({
      slots: { externalLookup: '<span data-testid="lookup-badge" />' },
    });
    const html = wrapper.html();

    expect(html.indexOf('lookup-badge')).toBeGreaterThan(
      html.indexOf('contact-row-phone')
    );
  });

  it('never shows "not available" rows', () => {
    const wrapper = mountInfo();

    expect(wrapper.text()).not.toContain('CONTACT_PANEL.NOT_AVAILABLE');
    expect(wrapper.find('[data-testid="contact-row-email"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="contact-row-company"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="contact-row-phone"]').exists()).toBe(
      true
    );
  });

  it('offers to add the empty fields', () => {
    const wrapper = mountInfo();

    expect(wrapper.find('[data-testid="contact-add-email"]').text()).toBe(
      'CONTACT_PANEL.ADD_EMAIL'
    );
    expect(
      wrapper.find('[data-testid="contact-add-company_name"]').exists()
    ).toBe(true);
    expect(
      wrapper.find('[data-testid="contact-add-phone_number"]').exists()
    ).toBe(false);
  });

  it('does not offer a company field when companies are managed apart', () => {
    const wrapper = mountInfo({ companies: true });

    expect(
      wrapper.find('[data-testid="contact-add-company_name"]').exists()
    ).toBe(false);
  });

  it('opens the empty field in edit mode and hides it again on cancel', async () => {
    const wrapper = mountInfo();

    await wrapper.find('[data-testid="contact-add-email"]').trigger('click');
    await wrapper.vm.$nextTick();

    const row = wrapper.find('[data-testid="contact-row-email"]');
    expect(row.exists()).toBe(true);
    const input = row.find('input');
    expect(input.exists()).toBe(true);

    row.findComponent({ name: 'InlineInput' }).vm.$emit('escapePress');
    await wrapper.vm.$nextTick();
    expect(wrapper.find('[data-testid="contact-row-email"]').exists()).toBe(
      false
    );
  });

  it('shows the channel of the conversation under the name, after "via"', () => {
    const wrapper = mountInfo({ inbox: { id: 3, name: 'WhatsApp Vendas' } });
    const channel = wrapper.find('[data-testid="contact-channel"]');

    expect(
      channel.findAll('span:not(.channel-icon)').map(el => el.text())
    ).toEqual(['CONTACT_PANEL.VIA', 'WhatsApp Vendas']);
    expect(
      channel.findComponent({ name: 'ChannelIcon' }).props('inbox')
    ).toEqual({ id: 3, name: 'WhatsApp Vendas' });
  });

  it('hides the channel line when the conversation has no inbox', () => {
    const wrapper = mountInfo();

    expect(wrapper.find('[data-testid="contact-channel"]').exists()).toBe(
      false
    );
  });

  it('uses the default avatar when the name is only a phone number', () => {
    const wrapper = mountInfo({
      contact: { ...CONTACT, name: '+5500000000000' },
    });

    expect(wrapper.findComponent('.avatar').props('name')).toBe('');
  });

  it('keeps merge and delete behind the more actions button', async () => {
    role.permissions = ['administrator'];
    const wrapper = mountInfo();

    expect(wrapper.find('[data-testid="contact-more-actions"]').exists()).toBe(
      false
    );
    await wrapper
      .find('[data-testid="contact-more-actions-toggle"]')
      .trigger('click');

    expect(wrapper.find('[data-testid="contact-more-actions"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="contact-delete"]').exists()).toBe(true);
  });

  it('does not offer delete to agents', async () => {
    const wrapper = mountInfo();

    await wrapper
      .find('[data-testid="contact-more-actions-toggle"]')
      .trigger('click');

    expect(wrapper.find('[data-testid="contact-more-actions"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="contact-delete"]').exists()).toBe(false);
  });

  it('offers no change to who can only look at contacts', () => {
    role.permissions = ['custom_role', 'conversation_manage', 'contact_view'];
    const wrapper = mountInfo();

    expect(
      wrapper.find('[data-testid="contact-more-actions-toggle"]').exists()
    ).toBe(false);
  });

  it('leaves the marks to their own section of the panel', () => {
    const wrapper = mountInfo();

    expect(wrapper.find('[data-testid="contact-marks"]').exists()).toBe(false);
  });
});
