import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactBubble from '../Contact.vue';
import LocationBubble from '../Location.vue';

const { attachment, permissions } = vi.hoisted(() => ({
  attachment: { value: {} },
  permissions: { value: true },
}));

vi.mock('../../provider.js', () => ({
  useMessageContext: () => ({
    attachments: ref([attachment.value]),
    sender: ref({ name: 'Bia' }),
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => permissions.value }),
}));

withFullI18n('pt_BR');

const show = (component, data) => {
  attachment.value = data;
  return mount(component, {
    global: { stubs: { BaseBubble: { template: '<div><slot /></div>' } } },
  });
};

describe('bubbles of a shared location or contact', () => {
  it('opens a contact of the account instead of saving it again', async () => {
    const data = {
      fallbackTitle: '+5511988887777',
      meta: { firstName: 'Maria', lastName: 'Souza', contactId: 7 },
    };
    const open = vi.spyOn(window, 'open').mockImplementation(() => {});
    permissions.value = true;
    const wrapper = show(ContactBubble, data);
    expect(wrapper.text()).toContain('Maria Souza');
    expect(wrapper.text()).toContain('+5511988887777');
    expect(wrapper.get('button').text()).toBe('Ver contato');
    await wrapper.get('button').trigger('click');
    expect(open.mock.calls[0][0]).toMatch(/\/contacts\/7$/);

    permissions.value = false;
    expect(show(ContactBubble, data).find('button').exists()).toBe(false);
  });

  it('still saves a contact that came from the customer', () => {
    const wrapper = show(ContactBubble, {
      fallbackTitle: '+5511988887777',
      meta: { firstName: 'Maria' },
    });
    expect(wrapper.get('button').text()).toBe('Salvar contato');
  });

  it('shows the coordinates of a location without a name', () => {
    const wrapper = show(LocationBubble, {
      coordinatesLat: -10.5,
      coordinatesLong: 20.25,
      fallbackTitle: null,
    });
    expect(wrapper.text()).toContain('-10.5, 20.25');
    expect(wrapper.get('a').attributes('href')).toBe(
      'https://maps.google.com/?q=-10.5,20.25'
    );
  });
});
