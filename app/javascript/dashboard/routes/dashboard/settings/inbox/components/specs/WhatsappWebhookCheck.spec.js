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
    const items = wrapper.findAll('[data-testid="webhook-check-list"] li');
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
});
