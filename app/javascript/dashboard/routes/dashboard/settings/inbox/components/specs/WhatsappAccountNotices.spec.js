import { flushPromises, mount } from '@vue/test-utils';
import WhatsappAccountNotices from '../WhatsappAccountNotices.vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';

vi.mock('dashboard/api/inboxHealth', () => ({
  default: { getWhatsappNotices: vi.fn() },
}));

const mountNotices = async () => {
  const wrapper = mount(WhatsappAccountNotices, { props: { inboxId: 7 } });
  await flushPromises();
  return wrapper;
};

describe('WhatsappAccountNotices', () => {
  it('lists what Meta warned about', async () => {
    InboxHealthAPI.getWhatsappNotices.mockResolvedValue({
      data: {
        payload: [
          {
            id: 2,
            title: 'Meta paused a template',
            body: 'Template: promo',
            occurred_at: '2026-12-18T12:00:00Z',
          },
          {
            id: 1,
            title: 'Meta blocked your WhatsApp account',
            body: 'Nothing can be sent.',
            occurred_at: '2026-12-17T12:00:00Z',
          },
        ],
      },
    });
    const wrapper = await mountNotices();

    expect(InboxHealthAPI.getWhatsappNotices).toHaveBeenCalledWith(7);
    expect(wrapper.get('h3').text()).toBe(
      'INBOX_MGMT.ACCOUNT_HEALTH.NOTICES_TITLE'
    );
    const items = wrapper.findAll('li');
    expect(items).toHaveLength(2);
    expect(items[0].text()).toContain('Meta paused a template');
    expect(items[0].text()).toContain('Template: promo');
    expect(items[0].get('time').text()).toContain('26');
  });

  it('shows nothing without notices or when loading fails', async () => {
    InboxHealthAPI.getWhatsappNotices.mockResolvedValueOnce({
      data: { payload: [] },
    });
    expect((await mountNotices()).find('section').exists()).toBe(false);

    InboxHealthAPI.getWhatsappNotices.mockRejectedValueOnce(new Error('403'));
    expect((await mountNotices()).find('section').exists()).toBe(false);
  });
});
