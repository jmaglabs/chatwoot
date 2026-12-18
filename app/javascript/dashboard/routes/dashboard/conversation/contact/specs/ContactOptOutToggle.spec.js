import { mount, flushPromises } from '@vue/test-utils';
import ContactOptOutToggle from '../ContactOptOutToggle.vue';
import CrmSendStopAPI from 'dashboard/api/crmSendStop';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmSendStop', () => ({
  default: {
    getContactOptOut: vi.fn(),
    markContactOptOut: vi.fn(),
    removeContactOptOut: vi.fn(),
  },
}));

const notOptedOut = (overrides = {}) => ({
  contact_id: 5,
  opted_out: false,
  reason: null,
  keyword: null,
  created_at: null,
  created_by: null,
  can_remove: false,
  ...overrides,
});

const optedOut = (overrides = {}) =>
  notOptedOut({
    opted_out: true,
    reason: 'keyword',
    keyword: 'SAIR',
    created_at: '2026-12-16T12:00:00Z',
    ...overrides,
  });

const mountToggle = async (contactId = 5) => {
  const wrapper = mount(ContactOptOutToggle, { props: { contactId } });
  await flushPromises();
  return wrapper;
};

const toggleSwitch = wrapper =>
  wrapper.get('[data-testid="contact-opt-out-switch"]');

describe('ContactOptOutToggle', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('shows the explanation on tap and hides it for another contact', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: notOptedOut() });
    const wrapper = await mountToggle();
    const help = '[data-testid="contact-opt-out-help"]';
    await wrapper
      .get('[data-testid="contact-opt-out-help-toggle"]')
      .trigger('click');
    expect(wrapper.get(help).text()).toBe('CRM_SEND_STOP.CONTACT.OFF_HELP');

    await wrapper.setProps({ contactId: 6 });
    await flushPromises();

    expect(wrapper.find(help).exists()).toBe(false);
  });

  it('has no explanation button while the contact is opted out', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: optedOut() });
    const wrapper = await mountToggle();
    expect(
      wrapper.find('[data-testid="contact-opt-out-help-toggle"]').exists()
    ).toBe(false);
  });

  it('lets an agent mark the contact', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: notOptedOut() });
    CrmSendStopAPI.markContactOptOut.mockResolvedValue({
      data: optedOut({ reason: 'manual', keyword: null }),
    });
    const wrapper = await mountToggle();

    expect(CrmSendStopAPI.getContactOptOut).toHaveBeenCalledWith(5);
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');
    expect(toggleSwitch(wrapper).attributes('disabled')).toBeUndefined();

    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.markContactOptOut).toHaveBeenCalledWith(5);
    expect(alert).toHaveBeenCalledWith('CRM_SEND_STOP.CONTACT.MARKED');
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('true');
    expect(wrapper.get('[data-testid="contact-opt-out"]').classes()).toContain(
      'bg-n-amber-3'
    );
  });

  it('does not let an agent remove the mark', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: optedOut() });
    const wrapper = await mountToggle();

    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('true');
    expect(toggleSwitch(wrapper).attributes('disabled')).toBeDefined();
    expect(
      wrapper.get('[data-testid="contact-opt-out-details"]').text()
    ).toContain('CRM_SEND_STOP.CONTACT.ON_KEYWORD');
    expect(
      wrapper.find('[data-testid="contact-opt-out-admin-only"]').exists()
    ).toBe(true);

    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();
    expect(CrmSendStopAPI.removeContactOptOut).not.toHaveBeenCalled();
  });

  it('lets an administrator remove the mark', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({
      data: optedOut({ can_remove: true }),
    });
    CrmSendStopAPI.removeContactOptOut.mockResolvedValue({
      data: notOptedOut({ can_remove: true }),
    });
    const wrapper = await mountToggle();

    expect(
      wrapper.find('[data-testid="contact-opt-out-admin-only"]').exists()
    ).toBe(false);
    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.removeContactOptOut).toHaveBeenCalledWith(5);
    expect(alert).toHaveBeenCalledWith('CRM_SEND_STOP.CONTACT.REMOVED');
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');
  });

  it('tells when the customer stopped marketing in WhatsApp, apart from the mark', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({
      data: notOptedOut({ marketing_opted_out_at: '2026-12-18T12:00:00Z' }),
    });
    const wrapper = await mountToggle();
    const line = '[data-testid="contact-marketing-opt-out"]';

    expect(wrapper.get(line).text()).toContain(
      'CRM_SEND_STOP.CONTACT.MARKETING_STOPPED'
    );
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');

    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: notOptedOut() });
    await wrapper.setProps({ contactId: 6 });
    await flushPromises();
    expect(wrapper.find(line).exists()).toBe(false);
  });

  it('reloads when the contact changes', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: notOptedOut() });
    const wrapper = await mountToggle();

    await wrapper.setProps({ contactId: 8 });
    await flushPromises();

    expect(CrmSendStopAPI.getContactOptOut).toHaveBeenLastCalledWith(8);
  });

  it('shows an error and stays locked when loading fails', async () => {
    CrmSendStopAPI.getContactOptOut.mockRejectedValue(new Error('offline'));
    const wrapper = await mountToggle();

    expect(wrapper.find('[data-testid="contact-opt-out-error"]').exists()).toBe(
      true
    );
    expect(toggleSwitch(wrapper).attributes('disabled')).toBeDefined();
  });

  it('alerts when the change fails', async () => {
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({ data: notOptedOut() });
    CrmSendStopAPI.markContactOptOut.mockRejectedValue(new Error('offline'));
    const wrapper = await mountToggle();

    await toggleSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('CRM_SEND_STOP.CONTACT.ERROR');
    expect(toggleSwitch(wrapper).attributes('aria-checked')).toBe('false');
  });
});
