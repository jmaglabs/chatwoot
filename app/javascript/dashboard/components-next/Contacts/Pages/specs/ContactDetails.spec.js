import { nextTick } from 'vue';
import { shallowMount } from '@vue/test-utils';
import ContactDetails from '../ContactDetails.vue';

const role = { current: 'administrator' };
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: { value: 'pt_BR' } }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn(), getters: {} }),
  useMapGetter: () => ({ value: {} }),
}));
const allowed = { permissions: [] };
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission => allowed.permissions.includes(permission),
  }),
}));
vi.mock('shared/composables/useExactTimestamp', () => ({
  useExactTimestamp: () => () => '',
}));

const open = vi.fn();
const openAnonymize = vi.fn();
const mountDetails = (contact = {}) =>
  shallowMount(ContactDetails, {
    props: {
      selectedContact: { id: 12, name: 'Contato fictício', ...contact },
    },
    global: {
      mocks: {
        $t: (key, params) => (params?.date ? `${key} ${params.date}` : key),
      },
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
        AnonymizeContactDialog: {
          name: 'AnonymizeContactDialog',
          props: ['contactId'],
          methods: { open: openAnonymize },
          template: '<i data-anonymize-dialog />',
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

describe('ContactDetails · what the role allows', () => {
  const form = wrapper => wrapper.find('[inert]');
  const texts = wrapper => wrapper.findAll('button').map(item => item.text());

  it('locks the form without "contact_edit" and hides delete without "contact_delete"', () => {
    allowed.permissions = [];
    const wrapper = mountDetails();

    expect(form(wrapper).exists()).toBe(true);
    expect(texts(wrapper)).not.toContain(
      'CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.UPDATE_BUTTON'
    );
    expect(texts(wrapper)).not.toContain(
      'CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT'
    );
  });

  it('opens each one with its own permission', () => {
    allowed.permissions = ['contact_edit', 'contact_delete'];
    const wrapper = mountDetails();

    expect(form(wrapper).exists()).toBe(false);
    expect(texts(wrapper)).toContain(
      'CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.UPDATE_BUTTON'
    );
    expect(texts(wrapper)).toContain('CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT');
  });
});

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

describe('ContactDetails · anonymize (LGPD)', () => {
  const anonymizeButton = wrapper =>
    wrapper
      .findAll('button')
      .find(button => button.text() === 'LGPD.ANONYMIZE.BUTTON');

  it('lets an administrator open the anonymization of this contact', async () => {
    role.current = 'administrator';
    const wrapper = mountDetails();
    await anonymizeButton(wrapper).trigger('click');

    expect(openAnonymize).toHaveBeenCalledTimes(1);
    expect(
      wrapper
        .findComponent({ name: 'AnonymizeContactDialog' })
        .props('contactId')
    ).toBe(12);
  });

  it('shows nothing about it to an agent', () => {
    role.current = 'agent';
    const wrapper = mountDetails();

    expect(anonymizeButton(wrapper)).toBeUndefined();
    expect(wrapper.find('[data-anonymize-dialog]').exists()).toBe(false);
  });
});

describe('ContactDetails · dates and labels', () => {
  const now = Date.now() / 1000;

  it('says when the contact was created and last active, in Portuguese', async () => {
    const wrapper = mountDetails({
      createdAt: now - 22 * 60 * 60,
      lastActivityAt: now - 5 * 60,
    });
    await nextTick();

    const dates = wrapper.find('[data-testid="contact-dates"]').text();
    expect(dates).toContain('CONTACTS_LAYOUT.DETAILS.CREATED_AT há 22 horas');
    expect(dates).toContain('•');
    expect(dates).toContain(
      'CONTACTS_LAYOUT.DETAILS.LAST_ACTIVITY há 5 minutos'
    );
  });

  it('hides the last activity when the contact never had one', async () => {
    const wrapper = mountDetails({ createdAt: now - 22 * 60 * 60 });
    await nextTick();

    const dates = wrapper.find('[data-testid="contact-dates"]').text();
    expect(dates).toContain('CONTACTS_LAYOUT.DETAILS.CREATED_AT há 22 horas');
    expect(dates).not.toContain('LAST_ACTIVITY');
    expect(dates).not.toContain('•');
  });

  it('puts a title above the labels', () => {
    const wrapper = mountDetails();

    expect(
      wrapper.find('[data-testid="contact-labels-block"] span').text()
    ).toBe('CONTACTS_LAYOUT.DETAILS.LABELS_TITLE');
  });
});
