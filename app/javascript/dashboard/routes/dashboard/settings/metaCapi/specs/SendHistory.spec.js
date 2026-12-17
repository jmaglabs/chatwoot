import { mount, flushPromises } from '@vue/test-utils';
import SendHistory from '../components/SendHistory.vue';
import MetaCapiAPI from 'dashboard/api/metaCapi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/metaCapi', () => ({
  default: {
    getEvents: vi.fn(),
    resendEvent: vi.fn(),
  },
}));

// Fictitious data only.
const event = (overrides = {}) => ({
  id: 1,
  meta_event: 'LeadSubmitted',
  event_time: '2026-12-18T12:00:00Z',
  status: 'sent',
  skip_reason: null,
  test: false,
  value: null,
  currency: null,
  attempts: 1,
  http_status: 200,
  error_message: null,
  can_retry: false,
  contact: { id: 9, name: 'Contato Teste' },
  ad: { id: 5, headline: 'Anúncio Teste' },
  ...overrides,
});

const page = (payload, meta = {}) => ({
  data: {
    payload,
    meta: { total: payload.length, page: 1, per_page: 25, ...meta },
  },
});

const mountHistory = async () => {
  const wrapper = mount(SendHistory, {
    props: { events: ['LeadSubmitted', 'Purchase'] },
    global: { stubs: { Spinner: true, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);

describe('Meta CAPI send history', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('lists the events with status, contact, ad and the reason', async () => {
    MetaCapiAPI.getEvents.mockResolvedValue(
      page([
        event(),
        event({
          id: 2,
          meta_event: 'Purchase',
          status: 'skipped',
          skip_reason: 'no_click',
          http_status: null,
        }),
        event({
          id: 3,
          status: 'failed',
          error_message: 'Invalid parameter',
          http_status: 400,
          attempts: 3,
          can_retry: true,
        }),
      ])
    );
    const wrapper = await mountHistory();

    expect(MetaCapiAPI.getEvents).toHaveBeenCalledWith({ page: 1 });
    const first = byTestId(wrapper, 'meta-history-row-1').text();
    expect(first).toContain('LeadSubmitted');
    expect(first).toContain('Contato Teste');
    expect(first).toContain('META_CAPI.HISTORY.AD');
    expect(byTestId(wrapper, 'meta-history-status-1').text()).toBe(
      'META_CAPI.HISTORY.STATUSES.sent'
    );
    expect(byTestId(wrapper, 'meta-history-reason-2').text()).toBe(
      'META_CAPI.HISTORY.SKIP_REASONS.no_click'
    );
    expect(byTestId(wrapper, 'meta-history-reason-3').text()).toBe(
      'Invalid parameter'
    );
    expect(wrapper.find('[data-testid="meta-history-resend-1"]').exists()).toBe(
      false
    );
    expect(byTestId(wrapper, 'meta-history-resend-3').exists()).toBe(true);
  });

  it('reloads from the first page when a filter changes', async () => {
    MetaCapiAPI.getEvents.mockResolvedValue(page([event()]));
    const wrapper = await mountHistory();

    await wrapper
      .get('[data-testid="meta-history-status"] select')
      .setValue('failed');
    await flushPromises();
    expect(MetaCapiAPI.getEvents).toHaveBeenLastCalledWith({
      page: 1,
      status: 'failed',
    });

    await wrapper
      .get('[data-testid="meta-history-event"] select')
      .setValue('Purchase');
    await flushPromises();
    expect(MetaCapiAPI.getEvents).toHaveBeenLastCalledWith({
      page: 1,
      status: 'failed',
      meta_event: 'Purchase',
    });
  });

  it('goes to the older page', async () => {
    MetaCapiAPI.getEvents.mockResolvedValue(page([event()], { total: 30 }));
    const wrapper = await mountHistory();

    await byTestId(wrapper, 'meta-history-next').trigger('click');
    await flushPromises();
    expect(MetaCapiAPI.getEvents).toHaveBeenLastCalledWith({ page: 2 });
  });

  it('sends a failed event again and updates the row', async () => {
    MetaCapiAPI.getEvents.mockResolvedValue(
      page([event({ id: 3, status: 'failed', can_retry: true })])
    );
    MetaCapiAPI.resendEvent.mockResolvedValue({
      data: event({ id: 3, status: 'pending', can_retry: false }),
    });
    const wrapper = await mountHistory();

    await byTestId(wrapper, 'meta-history-resend-3').trigger('click');
    await flushPromises();

    expect(MetaCapiAPI.resendEvent).toHaveBeenCalledWith(3);
    expect(byTestId(wrapper, 'meta-history-status-3').text()).toBe(
      'META_CAPI.HISTORY.STATUSES.pending'
    );
    expect(alert).toHaveBeenCalledWith('META_CAPI.HISTORY.RESENT');
  });

  it('shows the server message when the resend is refused', async () => {
    MetaCapiAPI.getEvents.mockResolvedValue(
      page([event({ id: 3, status: 'failed', can_retry: true })])
    );
    MetaCapiAPI.resendEvent.mockRejectedValue({
      response: { data: { message: 'Too old' } },
    });
    const wrapper = await mountHistory();

    await byTestId(wrapper, 'meta-history-resend-3').trigger('click');
    await flushPromises();

    expect(byTestId(wrapper, 'meta-history-row-3').text()).toContain('Too old');
  });

  it('says when there is nothing yet', async () => {
    MetaCapiAPI.getEvents.mockResolvedValue(page([]));
    const wrapper = await mountHistory();

    expect(byTestId(wrapper, 'meta-history-empty').text()).toBe(
      'META_CAPI.HISTORY.EMPTY'
    );
  });

  it('offers to try again when the list fails to load', async () => {
    MetaCapiAPI.getEvents.mockRejectedValueOnce(new Error('offline'));
    MetaCapiAPI.getEvents.mockResolvedValueOnce(page([event()]));
    const wrapper = await mountHistory();

    const error = byTestId(wrapper, 'meta-history-error');
    expect(error.text()).toContain('META_CAPI.HISTORY.LOAD_ERROR');
    await error.get('button').trigger('click');
    await flushPromises();
    expect(byTestId(wrapper, 'meta-history-row-1').exists()).toBe(true);
  });
});
