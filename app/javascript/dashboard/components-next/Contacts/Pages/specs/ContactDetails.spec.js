import { shallowMount } from '@vue/test-utils';
import ContactDetails from '../ContactDetails.vue';

const role = { current: 'administrator' };
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn(), getters: {} }),
  useMapGetter: () => ({ value: {} }),
}));
vi.mock('shared/composables/useExactTimestamp', () => ({
  useExactTimestamp: () => () => '',
}));

const open = vi.fn();
const mountDetails = () =>
  shallowMount(ContactDetails, {
    props: { selectedContact: { id: 12, name: 'Contato fictício' } },
    global: {
      mocks: { $t: key => key },
      directives: { tooltip: {} },
      stubs: {
        Policy: {
          props: ['permissions'],
          computed: {
            allowed() {
              return this.permissions.includes(role.current);
            },
          },
          template: '<div v-if="allowed"><slot /></div>',
        },
        Button: {
          props: ['label'],
          template: '<button>{{ label }}</button>',
        },
        ExportPersonDataDialog: {
          name: 'ExportPersonDataDialog',
          props: ['contactId'],
          methods: { open },
          template: '<i data-export-dialog />',
        },
      },
    },
  });

const exportButton = wrapper =>
  wrapper
    .findAll('button')
    .find(
      button => button.text() === 'CONTACTS_LAYOUT.DETAILS.PERSON_DATA.EXPORT'
    );

describe('ContactDetails · personal data (LGPD)', () => {
  it('lets an administrator open the export of this contact', async () => {
    role.current = 'administrator';
    const wrapper = mountDetails();
    await exportButton(wrapper).trigger('click');

    expect(open).toHaveBeenCalledTimes(1);
    expect(
      wrapper
        .findComponent({ name: 'ExportPersonDataDialog' })
        .props('contactId')
    ).toBe(12);
  });

  it('shows nothing about it to an agent', () => {
    role.current = 'agent';
    const wrapper = mountDetails();

    expect(exportButton(wrapper)).toBeUndefined();
    expect(wrapper.find('[data-export-dialog]').exists()).toBe(false);
  });
});
