import { mount, flushPromises } from '@vue/test-utils';
import CrmSendGuardsPage from '../CrmSendGuardsPage.vue';
import CrmSendGuardsAPI from 'dashboard/api/crmSendGuards';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmSendGuards', () => ({
  default: {
    get: vi.fn(),
    update: vi.fn(),
    listOutbound: vi.fn(),
  },
}));

const savedGuard = {
  id: 4,
  inbox_id: 9,
  enabled: true,
  min_interval_seconds: 30,
  random_delay_min_seconds: 5,
  random_delay_max_seconds: 20,
  window_start: '08:00',
  window_end: '18:00',
  window_days: [1, 2, 3, 4, 5],
  timezone: 'America/Sao_Paulo',
  effective_timezone: 'America/Sao_Paulo',
  hourly_cap: 60,
  daily_cap: null,
  max_bubble_chars: 300,
};

const defaultGuard = {
  id: null,
  inbox_id: 9,
  enabled: false,
  min_interval_seconds: 0,
  random_delay_min_seconds: 0,
  random_delay_max_seconds: 0,
  window_start: null,
  window_end: null,
  window_days: [0, 1, 2, 3, 4, 5, 6],
  timezone: null,
  effective_timezone: 'America/Sao_Paulo',
  hourly_cap: null,
  daily_cap: null,
  max_bubble_chars: null,
};

const queueRow = (overrides = {}) => ({
  id: 1,
  status: 'sent',
  content: 'Olá, tudo bem?',
  bubble_index: 0,
  source_type: 'followup',
  source_id: 3,
  conversation_id: 12,
  scheduled_at: '2026-12-16T12:00:00Z',
  sent_at: '2026-12-16T12:00:05Z',
  error_code: null,
  created_at: '2026-12-16T11:59:00Z',
  ...overrides,
});

const queueResponse = (rows, nextPage = null) => ({
  data: { payload: rows, meta: { current_page: 1, next_page: nextPage } },
});

const mountPage = async () => {
  const wrapper = mount(CrmSendGuardsPage, {
    props: { inbox: { id: 9 } },
    global: { stubs: { Icon: true, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const field = (wrapper, testId) =>
  wrapper.get(`input[data-testid="${testId}"]`);
const saveButton = wrapper => wrapper.get('[data-testid="guard-save"]');
const submit = async wrapper => {
  await wrapper.get('[data-testid="guard-form"]').trigger('submit');
  await flushPromises();
};

describe('CrmSendGuardsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmSendGuardsAPI.get.mockResolvedValue({ data: savedGuard });
    CrmSendGuardsAPI.update.mockImplementation((_id, data) =>
      Promise.resolve({ data: { ...savedGuard, ...data } })
    );
    CrmSendGuardsAPI.listOutbound.mockResolvedValue(queueResponse([]));
  });

  it('loads the saved brakes of the inbox into the form', async () => {
    const wrapper = await mountPage();

    expect(CrmSendGuardsAPI.get).toHaveBeenCalledWith(9);
    expect(
      wrapper.get('[data-testid="guard-enabled"]').attributes('aria-checked')
    ).toBe('true');
    expect(field(wrapper, 'guard-interval').element.value).toBe('30');
    expect(field(wrapper, 'guard-window-start').element.value).toBe('08:00');
    expect(field(wrapper, 'guard-bubble').element.value).toBe('300');
    expect(field(wrapper, 'guard-daily-cap').element.value).toBe('');
    expect(
      wrapper.get('[data-testid="guard-day-1"]').attributes('aria-pressed')
    ).toBe('true');
    expect(
      wrapper.get('[data-testid="guard-day-0"]').attributes('aria-pressed')
    ).toBe('false');
    expect(wrapper.get('select').element.value).toBe('America/Sao_Paulo');
  });

  it('starts switched off with no time zone chosen for a new inbox', async () => {
    CrmSendGuardsAPI.get.mockResolvedValue({ data: defaultGuard });
    const wrapper = await mountPage();

    expect(
      wrapper.get('[data-testid="guard-enabled"]').attributes('aria-checked')
    ).toBe('false');
    expect(wrapper.get('select').element.value).toBe('');
    expect(
      wrapper.get('[data-testid="guard-effective-timezone"]').text()
    ).toContain('CRM_SEND_GUARDS.WINDOW.TIMEZONE_HELP');
  });

  it('saves the form, turning empty fields into null or zero', async () => {
    CrmSendGuardsAPI.get.mockResolvedValue({ data: defaultGuard });
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="guard-enabled"]').trigger('click');
    await field(wrapper, 'guard-interval').setValue('45');
    await field(wrapper, 'guard-window-start').setValue('22:00');
    await field(wrapper, 'guard-window-end').setValue('06:00');
    await wrapper.get('[data-testid="guard-day-0"]').trigger('click');
    await wrapper.get('[data-testid="guard-day-6"]').trigger('click');
    await wrapper.get('select').setValue('America/Sao_Paulo');
    await field(wrapper, 'guard-hourly-cap').setValue('20');
    await submit(wrapper);

    expect(CrmSendGuardsAPI.update).toHaveBeenCalledWith(9, {
      enabled: true,
      min_interval_seconds: 45,
      random_delay_min_seconds: 0,
      random_delay_max_seconds: 0,
      window_start: '22:00',
      window_end: '06:00',
      window_days: [1, 2, 3, 4, 5],
      timezone: 'America/Sao_Paulo',
      hourly_cap: 20,
      daily_cap: null,
      max_bubble_chars: null,
    });
    expect(alert).toHaveBeenCalledWith('CRM_SEND_GUARDS.SAVED');
  });

  it('blocks saving while the random delay is reversed', async () => {
    const wrapper = await mountPage();

    await field(wrapper, 'guard-delay-min').setValue('50');
    await field(wrapper, 'guard-delay-max').setValue('10');

    expect(wrapper.get('[data-testid="guard-validation"]').text()).toBe(
      'CRM_SEND_GUARDS.VALIDATION.DELAY_ORDER'
    );
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
    await submit(wrapper);
    expect(CrmSendGuardsAPI.update).not.toHaveBeenCalled();
  });

  it('asks for both window times or none', async () => {
    const wrapper = await mountPage();

    await field(wrapper, 'guard-window-end').setValue('');
    expect(wrapper.get('[data-testid="guard-validation"]').text()).toBe(
      'CRM_SEND_GUARDS.VALIDATION.WINDOW_INCOMPLETE'
    );

    await field(wrapper, 'guard-window-start').setValue('');
    expect(wrapper.find('[data-testid="guard-validation"]').exists()).toBe(
      false
    );
  });

  it('asks for at least one day', async () => {
    CrmSendGuardsAPI.get.mockResolvedValue({
      data: { ...savedGuard, window_days: [1] },
    });
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="guard-day-1"]').trigger('click');
    expect(wrapper.get('[data-testid="guard-validation"]').text()).toBe(
      'CRM_SEND_GUARDS.VALIDATION.DAYS_BLANK'
    );
  });

  it('shows the server message when saving fails', async () => {
    CrmSendGuardsAPI.update.mockRejectedValue({
      response: { data: { message: 'Fuso horário inválido.' } },
    });
    const wrapper = await mountPage();

    await submit(wrapper);

    const error = wrapper.get('[data-testid="guard-save-error"]');
    expect(error.attributes('role')).toBe('alert');
    expect(error.text()).toBe('Fuso horário inválido.');
    expect(alert).not.toHaveBeenCalled();
  });

  it('offers a retry when the brakes cannot be loaded', async () => {
    CrmSendGuardsAPI.get.mockRejectedValueOnce(new Error('boom'));
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="guard-form"]').exists()).toBe(false);
    await wrapper.get('[data-testid="guard-retry"]').trigger('click');
    await flushPromises();

    expect(CrmSendGuardsAPI.get).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-testid="guard-form"]').exists()).toBe(true);
  });

  describe('outbound queue', () => {
    it('shows each row with a status chip coloured by outcome', async () => {
      CrmSendGuardsAPI.listOutbound.mockResolvedValue(
        queueResponse([
          queueRow({ id: 1, status: 'sent' }),
          queueRow({ id: 2, status: 'queued', sent_at: null, bubble_index: 1 }),
          queueRow({
            id: 3,
            status: 'failed',
            sent_at: null,
            error_code: 'message_invalid',
          }),
          queueRow({
            id: 4,
            status: 'skipped',
            sent_at: null,
            error_code: 'contact_blocked',
          }),
          queueRow({ id: 5, status: 'cancelled', sent_at: null }),
        ])
      );
      const wrapper = await mountPage();

      expect(CrmSendGuardsAPI.listOutbound).toHaveBeenCalledWith(9, {});
      const chips = wrapper.findAll('[data-testid="queue-status"]');
      const classesOf = status =>
        chips.find(chip => chip.attributes('data-status') === status).classes();

      expect(chips).toHaveLength(5);
      expect(classesOf('sent')).toContain('text-n-teal-11');
      expect(classesOf('queued')).toContain('bg-n-amber-3');
      expect(classesOf('failed')).toContain('bg-n-ruby-3');
      expect(classesOf('skipped')).toContain('bg-n-slate-3');
      expect(classesOf('cancelled')).toContain('bg-n-slate-3');
      chips
        .filter(chip => chip.attributes('data-status') !== 'failed')
        .forEach(chip => expect(chip.classes().join(' ')).not.toMatch(/ruby/));

      const text = wrapper.get('[data-testid="outbound-queue"]').text();
      expect(text).toContain('#12');
      expect(text).toContain('Olá, tudo bem?');
      expect(text).toContain('CRM_SEND_GUARDS.QUEUE.SOURCE.FOLLOWUP');
      expect(text).toContain('CRM_SEND_GUARDS.QUEUE.PART');
      expect(text).toContain(
        'CRM_SEND_GUARDS.QUEUE.ERROR_CODE.MESSAGE_INVALID'
      );
      expect(text).toContain(
        'CRM_SEND_GUARDS.QUEUE.ERROR_CODE.CONTACT_BLOCKED'
      );
    });

    it('shows an empty state when nothing was sent yet', async () => {
      const wrapper = await mountPage();

      expect(wrapper.find('[data-testid="queue-empty"]').exists()).toBe(true);
      expect(wrapper.find('[data-testid="queue-load-more"]').exists()).toBe(
        false
      );
    });

    it('filters by status and loads the next page', async () => {
      CrmSendGuardsAPI.listOutbound.mockResolvedValue(
        queueResponse([queueRow({ id: 1 })], 2)
      );
      const wrapper = await mountPage();

      CrmSendGuardsAPI.listOutbound.mockResolvedValueOnce(
        queueResponse([queueRow({ id: 7, status: 'queued' })], 2)
      );
      await wrapper.get('[data-testid="queue-filter-queued"]').trigger('click');
      await flushPromises();
      expect(CrmSendGuardsAPI.listOutbound).toHaveBeenLastCalledWith(9, {
        status: 'queued',
      });
      expect(
        wrapper
          .get('[data-testid="queue-filter-queued"]')
          .attributes('aria-pressed')
      ).toBe('true');

      CrmSendGuardsAPI.listOutbound.mockResolvedValueOnce(
        queueResponse([queueRow({ id: 8, status: 'queued' })])
      );
      await wrapper.get('[data-testid="queue-load-more"]').trigger('click');
      await flushPromises();

      expect(CrmSendGuardsAPI.listOutbound).toHaveBeenLastCalledWith(9, {
        status: 'queued',
        page: 2,
      });
      expect(wrapper.findAll('[data-testid="queue-row"]')).toHaveLength(2);
      expect(wrapper.find('[data-testid="queue-load-more"]').exists()).toBe(
        false
      );
    });

    it('shows an error when the queue cannot be loaded', async () => {
      CrmSendGuardsAPI.listOutbound.mockRejectedValue(new Error('boom'));
      const wrapper = await mountPage();

      expect(wrapper.get('[data-testid="queue-error"]').text()).toBe(
        'CRM_SEND_GUARDS.QUEUE.ERROR'
      );
    });
  });
});
