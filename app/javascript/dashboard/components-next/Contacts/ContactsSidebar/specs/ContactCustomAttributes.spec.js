import { ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import ContactCustomAttributes from '../ContactCustomAttributes.vue';

// Who may create a field: administrators and the roles with custom_attribute_manage.
const manager = vi.hoisted(() => ({ value: true }));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref([]),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}) }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission =>
      permission !== 'custom_attribute_manage' || manager.value,
  }),
}));

const mountAttributes = () =>
  shallowMount(ContactCustomAttributes, {
    props: { selectedContact: { id: 4, customAttributes: {} } },
    global: {
      stubs: {
        RouterLink: {
          props: ['to'],
          template: '<a :data-to="to.name"><slot :navigate="() => {}" /></a>',
        },
        Button: {
          props: ['label'],
          template: '<button>{{ label }}</button>',
        },
      },
    },
  });

describe('ContactCustomAttributes · no attributes yet', () => {
  it('says it in a short phrase and lets who manages the fields create one', () => {
    manager.value = true;
    const empty = mountAttributes().find(
      '[data-testid="contact-attributes-empty"]'
    );

    expect(empty.find('p').text()).toBe(
      'CONTACTS_LAYOUT.SIDEBAR.ATTRIBUTES.EMPTY_STATE_SHORT'
    );
    expect(empty.find('a').attributes('data-to')).toBe('attributes_list');
    expect(empty.find('button').text()).toBe(
      'CONTACTS_LAYOUT.SIDEBAR.ATTRIBUTES.CREATE_ATTRIBUTE'
    );
  });

  it('shows only the phrase to an agent', () => {
    manager.value = false;
    const empty = mountAttributes().find(
      '[data-testid="contact-attributes-empty"]'
    );

    expect(empty.find('p').exists()).toBe(true);
    expect(empty.find('button').exists()).toBe(false);
  });
});
