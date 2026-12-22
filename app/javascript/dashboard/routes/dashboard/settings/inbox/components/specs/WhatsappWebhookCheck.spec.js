import { flushPromises, mount } from '@vue/test-utils';
import WhatsappWebhookCheck from '../WhatsappWebhookCheck.vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';

vi.mock('dashboard/api/inboxHealth', () => ({
  default: { getWebhookCheck: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key),
    te: key =>
      !key.endsWith('.unknown_reason') && !key.includes('.FAILURE_TIPS.x'),
    locale: { value: 'en' },
  }),
}));

const PREFIX = 'INBOX_MGMT.WEBHOOK_CHECK';
const base = {
  state: 'working',
  checked_at: null,
  callback_url: 'https://chat.example.test/webhooks/whatsapp',
  last_event: { at: '2026-12-22T12:00:00Z', field: 'messages', signed: true },
  last_failure: null,
  checks: [],
};

const mountCheck = async data => {
  InboxHealthAPI.getWebhookCheck.mockResolvedValue({ data });
  const wrapper = mount(WhatsappWebhookCheck, {
    props: { inboxId: 14 },
  });
  await flushPromises();
  return wrapper;
};

describe('WhatsappWebhookCheck', () => {
  beforeEach(() => InboxHealthAPI.getWebhookCheck.mockReset());

  it('opens with what this server saw, without asking Meta', async () => {
    const wrapper = await mountCheck(base);

    expect(InboxHealthAPI.getWebhookCheck).toHaveBeenCalledWith(14, {
      live: false,
    });
    const state = wrapper.get('[data-testid="webhook-check-state"]').text();
    expect(state).toContain(`${PREFIX}.STATES.WORKING`);
    expect(state).toContain(`${PREFIX}.TIPS.WORKING`);
    expect(state).toContain(`${PREFIX}.TEST_NOTE`);
    expect(
      wrapper.get('[data-testid="webhook-check-last-event"]').text()
    ).toContain(`${PREFIX}.LAST_EVENT.OK`);
    expect(
      wrapper.get('[data-testid="webhook-check-last-failure"]').text()
    ).toContain(`${PREFIX}.LAST_FAILURE.NONE`);
    expect(wrapper.text()).toContain(base.callback_url);
  });

  it('says what to do when the last events were refused', async () => {
    const wrapper = await mountCheck({
      ...base,
      state: 'error',
      last_failure: {
        at: '2026-12-22T13:00:00Z',
        reason: 'invalid_signature',
        field: 'messages',
      },
    });

    const state = wrapper.get('[data-testid="webhook-check-state"]').text();
    expect(state).toContain(`${PREFIX}.STATES.ERROR`);
    expect(state).toContain(`${PREFIX}.FAILURE_TIPS.invalid_signature`);
    expect(
      wrapper.get('[data-testid="webhook-check-last-failure"]').text()
    ).toContain(`${PREFIX}.FAILURE_REASONS.invalid_signature`);
  });

  it('shows no recent events without a last event', async () => {
    const wrapper = await mountCheck({
      ...base,
      state: 'no_recent_events',
      last_event: null,
    });

    expect(wrapper.text()).toContain(`${PREFIX}.STATES.NO_RECENT_EVENTS`);
    expect(wrapper.text()).toContain(`${PREFIX}.LAST_EVENT.NONE`);
  });

  it('tests now at Meta and lists each check with what to do', async () => {
    const wrapper = await mountCheck(base);
    InboxHealthAPI.getWebhookCheck.mockResolvedValue({
      data: {
        ...base,
        state: 'error',
        checked_at: '2026-12-22T14:00:00Z',
        checks: [
          {
            key: 'callback',
            status: 'ok',
            level: 'application',
            url: base.callback_url,
          },
          { key: 'waba_subscription', status: 'ok', apps: ['App QA'] },
          { key: 'app_secret', status: 'ok' },
          {
            key: 'app_fields',
            status: 'error',
            reason: 'missing_fields',
            missing: ['messages'],
          },
          {
            key: 'extra',
            status: 'unknown',
            reason: 'meta_error',
            message: 'Temporary',
          },
        ],
      },
    });

    await wrapper
      .get('[data-testid="webhook-check-test-now"]')
      .trigger('click');
    await flushPromises();

    expect(InboxHealthAPI.getWebhookCheck).toHaveBeenLastCalledWith(14, {
      live: true,
    });
    const items = wrapper.findAll('[data-testid="webhook-check-list"] > li');
    expect(items.map(item => item.attributes('data-status'))).toEqual([
      'ok',
      'ok',
      'ok',
      'error',
      'unknown',
    ]);
    expect(items[0].text()).toContain(`${PREFIX}.LEVELS.application`);
    expect(items[1].text()).toContain('App QA');
    expect(items[3].text()).toContain(
      `${PREFIX}.CHECKS.app_fields.missing_fields`
    );
    expect(items[3].text()).toContain('messages');
    expect(items[4].text()).toContain(`${PREFIX}.META_ERROR_WITH_MESSAGE`);
    const state = wrapper.get('[data-testid="webhook-check-state"]').text();
    expect(state).toContain(`${PREFIX}.TIPS.FIX_BELOW`);
    expect(state).toContain(`${PREFIX}.CHECKED_AT`);
  });

  it('shows a clear message when the test fails', async () => {
    const wrapper = await mountCheck(base);
    InboxHealthAPI.getWebhookCheck.mockRejectedValueOnce(new Error('network'));

    await wrapper
      .get('[data-testid="webhook-check-test-now"]')
      .trigger('click');
    await flushPromises();

    expect(wrapper.get('[role="alert"]').text()).toBe(`${PREFIX}.TEST_ERROR`);
    expect(wrapper.text()).toContain(`${PREFIX}.STATES.WORKING`);
  });

  it('waits 30 s between tests and counts down when the server asks to wait', async () => {
    vi.useFakeTimers();
    try {
      const wrapper = await mountCheck(base);
      InboxHealthAPI.getWebhookCheck.mockRejectedValueOnce({
        response: {
          status: 429,
          data: { error: 'too_many_checks', retry_after: 3 },
        },
      });

      const button = wrapper.get('[data-testid="webhook-check-test-now"]');
      await button.trigger('click');
      await flushPromises();

      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(
        wrapper.get('[data-testid="webhook-check-wait"]').text()
      ).toContain(`${PREFIX}.TOO_MANY {"seconds":3}`);
      expect(button.attributes('disabled')).toBeDefined();
      expect(button.text()).toContain(`${PREFIX}.WAIT {"seconds":3}`);

      vi.advanceTimersByTime(3000);
      await flushPromises();
      expect(wrapper.find('[data-testid="webhook-check-wait"]').exists()).toBe(
        false
      );
      expect(button.attributes('disabled')).toBeUndefined();
    } finally {
      vi.useRealTimers();
    }
  });

  it('shows why the signature failed and how many were refused in a row', async () => {
    const wrapper = await mountCheck({
      ...base,
      state: 'error',
      last_failure: {
        at: '2026-12-22T13:00:00Z',
        reason: 'invalid_signature',
        detail: 'secret_mismatch',
        count: 42,
        field: 'messages',
      },
    });

    const failure = wrapper
      .get('[data-testid="webhook-check-last-failure"]')
      .text();
    expect(failure).toContain(`${PREFIX}.FAILURE_DETAILS.secret_mismatch`);
    expect(
      wrapper.get('[data-testid="webhook-check-failure-count"]').text()
    ).toContain('"count":42');
  });

  it('shows an old refusal in neutral when an event was accepted after it', async () => {
    const wrapper = await mountCheck({
      ...base,
      last_event: {
        at: '2026-12-22T19:31:00Z',
        field: 'messages',
        signed: true,
      },
      last_failure: {
        at: '2026-12-22T19:20:00Z',
        reason: 'invalid_signature',
        detail: 'secret_mismatch',
        field: 'messages',
        recent_count: 3,
        status: 'resolved',
      },
    });

    const reason = wrapper.get('[data-testid="webhook-check-failure-reason"]');
    expect(reason.classes()).toContain('text-n-slate-11');
    expect(reason.classes()).not.toContain('text-n-ruby-11');
    expect(
      wrapper.get('[data-testid="webhook-check-failure-note"]').text()
    ).toBe(`${PREFIX}.LAST_FAILURE.RESOLVED`);
    expect(
      wrapper.get('[data-testid="webhook-check-failure-recent"]').text()
    ).toContain('"count":3');
    expect(
      wrapper.find('[data-testid="webhook-check-failure-count"]').exists()
    ).toBe(false);
    expect(wrapper.get('[data-testid="webhook-check-state"]').text()).toContain(
      `${PREFIX}.TIPS.WORKING`
    );
  });

  it('keeps red and explains when another app keeps calling with another secret', async () => {
    const wrapper = await mountCheck({
      ...base,
      last_failure: {
        at: '2026-12-22T11:59:00Z',
        reason: 'invalid_signature',
        detail: 'secret_mismatch',
        field: 'messages',
        recent_count: 12,
        status: 'interleaved',
      },
    });

    const reason = wrapper.get('[data-testid="webhook-check-failure-reason"]');
    expect(reason.classes()).toContain('text-n-ruby-11');
    expect(
      wrapper.get('[data-testid="webhook-check-failure-note"]').text()
    ).toBe(`${PREFIX}.LAST_FAILURE.INTERLEAVED`);
    const state = wrapper.get('[data-testid="webhook-check-state"]').text();
    expect(state).toContain(`${PREFIX}.STATES.WORKING`);
    expect(state).toContain(`${PREFIX}.LAST_FAILURE.INTERLEAVED`);
  });

  it('keeps red without a note when the refusal is the newest event', async () => {
    const wrapper = await mountCheck({
      ...base,
      state: 'error',
      last_failure: {
        at: '2026-12-22T13:00:00Z',
        reason: 'invalid_signature',
        field: 'messages',
        recent_count: 1,
        status: 'current',
      },
    });

    expect(
      wrapper.get('[data-testid="webhook-check-failure-reason"]').classes()
    ).toContain('text-n-ruby-11');
    expect(
      wrapper.find('[data-testid="webhook-check-failure-note"]').exists()
    ).toBe(false);
  });

  it('lists the apps of the WhatsApp account, which one is the inbox app and which points here', async () => {
    const wrapper = await mountCheck(base);
    InboxHealthAPI.getWebhookCheck.mockResolvedValue({
      data: {
        ...base,
        checked_at: '2026-12-22T14:00:00Z',
        app: { id: '3003', name: 'App QA', source: 'saved' },
        checks: [
          {
            key: 'waba_subscription',
            status: 'ok',
            app_id: '3003',
            app_name: 'App QA',
            apps: [
              { id: '3003', name: 'App QA', saved: true, points_here: true },
              { id: '4004', name: 'Outro', saved: false, points_here: false },
              { id: '5005', name: 'Agente', saved: false, points_here: null },
            ],
          },
          {
            key: 'app_secret',
            status: 'error',
            reason: 'mismatch',
            app_id: '3003',
            app_name: 'App QA',
            owner: { id: '4004', name: 'Outro' },
          },
        ],
      },
    });

    await wrapper
      .get('[data-testid="webhook-check-test-now"]')
      .trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-testid="webhook-check-app"]').text()).toContain(
      'App QA (ID 3003), INBOX_MGMT.WEBHOOK_CHECK.APP_SOURCES.saved'
    );
    const apps = wrapper.findAll('[data-testid="webhook-check-apps"] li');
    expect(apps.map(app => app.attributes('data-here'))).toEqual([
      'true',
      'false',
      'false',
    ]);
    expect(apps[0].text()).toContain('App QA (ID 3003)');
    expect(apps[0].text()).toContain('MARKERS.saved');
    expect(apps[0].text()).toContain('MARKERS.points_here');
    expect(apps[1].text()).toContain('MARKERS.points_elsewhere');
    expect(apps[2].text()).toContain('MARKERS.points_unknown');
    const items = wrapper.findAll('[data-testid="webhook-check-list"] > li');
    expect(items[0].text()).toContain('"apps":"App QA, Outro, Agente"');
    expect(items[1].text()).toContain('"app":"App QA (ID 3003)"');
    expect(items[1].text()).toContain(
      'CHECKS.app_secret.OWNER {"owner":"Outro (ID 4004)"}'
    );
    expect(
      wrapper.get('[data-testid="webhook-check-test-now"]').text()
    ).toContain(`${PREFIX}.WAIT`);
  });
});
