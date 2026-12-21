import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactLeadToggle from '../ContactLeadToggle.vue';
import ContactAPI from 'dashboard/api/contacts';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
const canEdit = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => canEdit.value }),
}));
vi.mock('dashboard/api/contacts', () => ({
  default: {
    getLead: vi.fn(),
    markAsLead: vi.fn(),
    unmarkAsLead: vi.fn(),
    updateLead: vi.fn(),
  },
}));

withFullI18n();

const NOT_LEAD = { contact_id: 5, lead: false };
const LEAD = {
  contact_id: 5,
  lead: true,
  origin: 'rule',
  origin_name: 'Anúncio',
  marked_at: '2026-12-16T12:00:00Z',
  status: 'new',
  temperature: null,
};
const UNMARKED = {
  ...LEAD,
  lead: false,
  unmarked_at: '2026-12-16T13:00:00Z',
  unmarked_by_name: 'Ana',
};

const mountToggle = async (contactId = 5) => {
  const wrapper = mount(ContactLeadToggle, {
    props: { contactId },
    global: {
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
    },
  });
  await flushPromises();
  return wrapper;
};

const toggleSwitch = wrapper =>
  wrapper.get('[data-testid="contact-lead-switch"]');
const details = wrapper =>
  wrapper.get('[data-testid="contact-lead-details"]').text();

describe('ContactLeadToggle', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows the explanation on tap while the contact is not a lead', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: NOT_LEAD });
    const wrapper = await mountToggle();
    const help = '[data-testid="contact-lead-help"]';
    const button = wrapper.get('[data-testid="contact-lead-help-toggle"]');
    expect(wrapper.find(help).exists()).toBe(false);
    expect(button.attributes('aria-expanded')).toBe('false');

    await button.trigger('click');

    expect(button.attributes('aria-expanded')).toBe('true');
    expect(wrapper.get(help).text()).not.toBe('');
  });

  it('has no explanation button once the contact is a lead', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: LEAD });
    const wrapper = await mountToggle();
    expect(
      wrapper.find('[data-testid="contact-lead-help-toggle"]').exists()
    ).toBe(false);
  });

  it('marks the contact by hand', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: NOT_LEAD });
    ContactAPI.markAsLead.mockResolvedValue({
      data: { ...LEAD, origin: 'manual', origin_name: 'Ana' },
    });
    const wrapper = await mountToggle();
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');

    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(ContactAPI.markAsLead).toHaveBeenCalledWith(5);
    expect(alert).toHaveBeenCalledWith('Contact marked as a lead.');
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('true');
    expect(details(wrapper)).toContain('Marked by Ana, on ');
  });

  it('shows the rule that marked the contact and lets anyone unmark it', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: LEAD });
    ContactAPI.unmarkAsLead.mockResolvedValue({ data: UNMARKED });
    const wrapper = await mountToggle();
    expect(details(wrapper)).toContain('Rule "Anúncio", on ');

    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(ContactAPI.unmarkAsLead).toHaveBeenCalledWith(5);
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');
    expect(details(wrapper)).toContain('Unmarked by Ana on ');
    expect(details(wrapper)).toContain(
      'Rules will not mark this contact again.'
    );
  });

  it('reloads when the contact changes', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: NOT_LEAD });
    const wrapper = await mountToggle();

    await wrapper.setProps({ contactId: 8 });
    await flushPromises();

    expect(ContactAPI.getLead).toHaveBeenLastCalledWith(8);
  });

  it('stays locked when the contact could not be checked', async () => {
    ContactAPI.getLead.mockRejectedValue(new Error('offline'));
    const wrapper = await mountToggle();

    expect(wrapper.find('[data-testid="contact-lead-error"]').exists()).toBe(
      true
    );
    expect(toggleSwitch(wrapper).attributes('disabled')).toBeDefined();
  });

  it('keeps the previous state when saving fails', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: NOT_LEAD });
    ContactAPI.markAsLead.mockRejectedValue(new Error('offline'));
    const wrapper = await mountToggle();

    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Could not save. Try again.');
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');
  });

  it('changes the temperature right there', async () => {
    ContactAPI.getLead.mockResolvedValue({ data: LEAD });
    ContactAPI.updateLead.mockResolvedValue({
      data: { ...LEAD, temperature: 'hot' },
    });
    const wrapper = await mountToggle();
    const picker = wrapper.get(
      '[data-testid="lead-temperature-picker"] button'
    );
    expect(picker.attributes('aria-label')).toBe('Temperature: Not set');

    await picker.trigger('click');
    await flushPromises();
    await wrapper
      .findAll('[role="menuitemradio"]')
      .find(item => item.text().includes('Hot'))
      .trigger('click');
    await flushPromises();

    expect(ContactAPI.updateLead).toHaveBeenCalledWith(5, {
      temperature: 'hot',
    });
    expect(picker.text()).toContain('Hot');
  });

  it.each([
    [
      { status: 'customer', status_changed_by_name: 'Ana' },
      ['Customer since ', ', marked by Ana.'],
    ],
    [
      { status: 'customer', status_from_card: true },
      ['Customer since ', ', from a won card.'],
    ],
    [
      {
        status: 'lost',
        status_changed_by_name: 'Ana',
        lost_reason: 'other',
        lost_reason_text: 'Moved away',
      },
      ['Lost on ', ', marked by Ana: Moved away.'],
    ],
  ])('tells how the lead ended: %o', async (data, texts) => {
    ContactAPI.getLead.mockResolvedValue({
      data: { ...LEAD, status_changed_at: '2026-12-17T12:00:00Z', ...data },
    });
    const wrapper = await mountToggle();
    const outcome = wrapper.get('[data-testid="contact-lead-outcome"]').text();
    texts.forEach(text => expect(outcome).toContain(text));
  });
});
