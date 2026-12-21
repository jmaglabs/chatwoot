import { shallowMount } from '@vue/test-utils';
import ContactMarks from '../ContactMarks.vue';

const ui = vi.hoisted(() => ({ open: false, leads: true, toggle: vi.fn() }));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ isModuleOn: () => ui.leads }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    isContactSidebarItemOpen: () => ui.open,
    toggleSidebarUIState: ui.toggle,
  }),
}));

const AccordionItem = {
  name: 'AccordionItem',
  props: {
    title: String,
    isOpen: Boolean,
    compact: Boolean,
    fixed: Boolean,
  },
  emits: ['toggle'],
  template:
    '<section><header>{{ title }}<slot name="button" /></header><div v-if="isOpen"><slot /></div></section>',
};

const mountMarks = () =>
  shallowMount(ContactMarks, {
    props: { contactId: 7 },
    global: {
      mocks: { $t: key => key },
      stubs: { AccordionItem },
    },
  });

describe('ContactMarks on the contact page', () => {
  beforeEach(() => {
    ui.open = false;
    ui.leads = true;
    ui.toggle.mockClear();
  });

  it('is a section with the same title as in the conversation panel', () => {
    const section = mountMarks().findComponent({ name: 'AccordionItem' });

    expect(section.props('title')).toBe('CONTACT_PANEL.MARKS');
    expect(section.props('compact')).toBe(true);
  });

  it('shows the tags of the active marks while closed', () => {
    const summary = mountMarks().findComponent({ name: 'ContactMarksSummary' });

    expect(summary.exists()).toBe(true);
    expect(summary.props()).toMatchObject({ contactId: 7, showLead: true });
  });

  it('shows the switches when open and hides the tags', () => {
    ui.open = true;
    const wrapper = mountMarks();

    expect(
      wrapper.findComponent({ name: 'ContactMarksSummary' }).exists()
    ).toBe(false);
    expect(wrapper.findComponent({ name: 'ContactLeadToggle' }).exists()).toBe(
      true
    );
    expect(
      wrapper.findComponent({ name: 'ContactOptOutToggle' }).exists()
    ).toBe(true);
    expect(
      wrapper.findComponent({ name: 'ContactBlacklistToggle' }).props()
    ).toMatchObject({ contactId: 7 });
  });

  it('leaves the lead switch out when the leads module is off', () => {
    ui.open = true;
    ui.leads = false;
    const wrapper = mountMarks();

    expect(wrapper.findComponent({ name: 'ContactLeadToggle' }).exists()).toBe(
      false
    );
  });

  it('remembers open or closed with the same setting as the panel', async () => {
    await mountMarks()
      .findComponent({ name: 'AccordionItem' })
      .vm.$emit('toggle');

    expect(ui.toggle).toHaveBeenCalledWith('is_contact_marks_open');
  });
});
