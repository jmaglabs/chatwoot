import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactMarksSummary from '../ContactMarksSummary.vue';
import ContactAPI from 'dashboard/api/contacts';
import ContactBlacklistAPI from 'dashboard/api/contactBlacklist';
import CrmSendStopAPI from 'dashboard/api/crmSendStop';
import ContactAiBlockAPI from 'dashboard/api/contactAiBlock';

vi.mock('dashboard/api/contacts', () => ({ default: { getLead: vi.fn() } }));
vi.mock('dashboard/api/contactBlacklist', () => ({
  default: { getContact: vi.fn() },
}));
vi.mock('dashboard/api/crmSendStop', () => ({
  default: { getContactOptOut: vi.fn() },
}));
vi.mock('dashboard/api/contactAiBlock', () => ({
  default: { get: vi.fn() },
}));

withFullI18n('pt_BR');

const mountSummary = async (props = {}) => {
  const wrapper = mount(ContactMarksSummary, {
    props: { contactId: 5, ...props },
  });
  await flushPromises();
  return wrapper;
};

const badges = wrapper =>
  wrapper
    .findAll('[data-testid="contact-marks-badge"]')
    .map(badge => badge.text());

const answer = ({
  lead = false,
  optedOut = false,
  blacklisted = false,
} = {}) => {
  ContactBlacklistAPI.getContact.mockResolvedValue({ data: { blacklisted } });
  ContactAPI.getLead.mockResolvedValue({ data: { contact_id: 5, lead } });
  CrmSendStopAPI.getContactOptOut.mockResolvedValue({
    data: { contact_id: 5, opted_out: optedOut },
  });
};

describe('ContactMarksSummary', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    ContactBlacklistAPI.getContact.mockResolvedValue({
      data: { blacklisted: false },
    });
    ContactAiBlockAPI.get.mockResolvedValue({ data: { ai_blocked: false } });
  });

  it('shows the AI blocked tag', async () => {
    answer({ optedOut: true });
    ContactAiBlockAPI.get.mockResolvedValue({
      data: { contact_id: 88, ai_blocked: true },
    });
    const wrapper = await mountSummary({ contactId: 88 });

    expect(ContactAiBlockAPI.get).toHaveBeenCalledWith(88);
    expect(badges(wrapper)).toEqual(['Sem automáticas', 'IA bloqueada']);
  });

  it('shows the blacklist tag', async () => {
    answer({ blacklisted: true });
    const wrapper = await mountSummary({ contactId: 77 });

    expect(badges(wrapper)).toEqual(['Blacklist']);
  });

  it('shows nothing when no mark is on', async () => {
    answer();
    const wrapper = await mountSummary();

    expect(badges(wrapper)).toEqual([]);
    expect(wrapper.text()).toBe('');
  });

  it('shows a tag for each mark that is on', async () => {
    answer({ lead: true, optedOut: true });
    const wrapper = await mountSummary();

    expect(badges(wrapper)).toEqual(['Lead', 'Sem automáticas']);
    expect(ContactAPI.getLead).toHaveBeenCalledWith(5);
    expect(CrmSendStopAPI.getContactOptOut).toHaveBeenCalledWith(5);
  });

  it('skips the lead tag when the leads module is off', async () => {
    answer({ lead: true, optedOut: true });
    const wrapper = await mountSummary({ showLead: false });

    expect(badges(wrapper)).toEqual(['Sem automáticas']);
    expect(ContactAPI.getLead).not.toHaveBeenCalled();
  });

  it('keeps the other tag when one of the requests fails', async () => {
    ContactAPI.getLead.mockRejectedValue(new Error('offline'));
    CrmSendStopAPI.getContactOptOut.mockResolvedValue({
      data: { opted_out: true },
    });
    const wrapper = await mountSummary();

    expect(badges(wrapper)).toEqual(['Sem automáticas']);
  });

  it('reloads the tags when the contact changes', async () => {
    answer({ lead: true });
    const wrapper = await mountSummary();
    expect(badges(wrapper)).toEqual(['Lead']);

    answer({ optedOut: true });
    await wrapper.setProps({ contactId: 6 });
    await flushPromises();

    expect(ContactAPI.getLead).toHaveBeenLastCalledWith(6);
    expect(badges(wrapper)).toEqual(['Sem automáticas']);
  });
});
