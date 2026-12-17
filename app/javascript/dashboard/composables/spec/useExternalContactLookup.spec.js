import { effectScope, nextTick, ref } from 'vue';
import { flushPromises } from '@vue/test-utils';
import { useExternalContactLookup } from '../useExternalContactLookup';
import ExternalContactLookupAPI from 'dashboard/api/integrations/externalContactLookup';

vi.mock('dashboard/api/integrations/externalContactLookup', () => ({
  default: { lookup: vi.fn() },
}));

// A request the test resolves by hand; rejects like axios when aborted.
const pendingRequests = [];
const deferredLookup = () =>
  ExternalContactLookupAPI.lookup.mockImplementation(
    (conversationId, { refresh, signal }) =>
      new Promise((resolve, reject) => {
        signal?.addEventListener('abort', () => {
          const error = new Error('canceled');
          error.name = 'CanceledError';
          reject(error);
        });
        pendingRequests.push({ conversationId, refresh, resolve, reject });
      })
  );

const answer = (conversationId, extra = {}) => ({
  data: {
    status: 'found',
    data: { found: true, name: `Cliente ${conversationId}`, fields: [] },
    looked_up_at: '2026-12-17T12:00:00Z',
    cached: false,
    error_code: null,
    system_name: 'CRM Exemplo',
    conversation_id: conversationId,
    contact_id: 7,
    ...extra,
  },
});

const setup = ({ conversationId = 1, enabled = true } = {}) => {
  const scope = effectScope();
  const refs = {
    conversationId: ref(conversationId),
    enabled: ref(enabled),
    contactKey: ref('7|+5511900000000||'),
  };
  const lookup = scope.run(() => useExternalContactLookup(refs));
  return { scope, refs, lookup };
};

describe('useExternalContactLookup', () => {
  beforeEach(() => {
    pendingRequests.length = 0;
    ExternalContactLookupAPI.lookup.mockReset();
  });

  it('does nothing while the integration is off', async () => {
    const { lookup, scope } = setup({ enabled: false });
    await flushPromises();

    expect(ExternalContactLookupAPI.lookup).not.toHaveBeenCalled();
    expect(lookup.status.value).toBe('idle');
    scope.stop();
  });

  it('loads the record of the open conversation', async () => {
    ExternalContactLookupAPI.lookup.mockResolvedValue(answer(1));
    const { lookup, scope } = setup();
    expect(lookup.status.value).toBe('loading');
    await flushPromises();

    expect(lookup.status.value).toBe('found');
    expect(lookup.result.value.data.name).toBe('Cliente 1');
    expect(lookup.systemName.value).toBe('CRM Exemplo');
    expect(ExternalContactLookupAPI.lookup).toHaveBeenCalledWith(1, {
      refresh: false,
      signal: expect.any(AbortSignal),
    });
    scope.stop();
  });

  it('never shows the answer of the previous conversation after a fast switch', async () => {
    deferredLookup();
    const { lookup, refs, scope } = setup();
    await nextTick();

    refs.conversationId.value = 2;
    await nextTick();
    expect(lookup.result.value).toBeNull();
    expect(lookup.status.value).toBe('loading');

    // The old request was aborted; even a late answer for it must be ignored.
    pendingRequests[0].resolve(answer(1));
    pendingRequests[1].resolve(answer(2));
    await flushPromises();

    expect(lookup.status.value).toBe('found');
    expect(lookup.result.value.data.name).toBe('Cliente 2');
    scope.stop();
  });

  it('ignores an answer that belongs to another conversation', async () => {
    ExternalContactLookupAPI.lookup.mockResolvedValue(answer(99));
    const { lookup, scope } = setup();
    await flushPromises();

    expect(lookup.result.value).toBeNull();
    expect(lookup.status.value).toBe('loading');
    scope.stop();
  });

  it('keeps the current data while refreshing and skips the cache', async () => {
    ExternalContactLookupAPI.lookup.mockResolvedValueOnce(answer(1));
    const { lookup, scope } = setup();
    await flushPromises();

    deferredLookup();
    lookup.refresh();
    await nextTick();
    expect(lookup.result.value.data.name).toBe('Cliente 1');
    expect(pendingRequests[0].refresh).toBe(true);

    pendingRequests[0].resolve(answer(1, { status: 'not_found', data: null }));
    await flushPromises();
    expect(lookup.status.value).toBe('not_found');
    scope.stop();
  });

  it('reloads when the contact phone changes', async () => {
    ExternalContactLookupAPI.lookup.mockResolvedValue(answer(1));
    const { refs, scope } = setup();
    await flushPromises();

    refs.contactKey.value = '7|+5511911111111||';
    await flushPromises();
    expect(ExternalContactLookupAPI.lookup).toHaveBeenCalledTimes(2);
    scope.stop();
  });

  it('shows the error state returned by the server', async () => {
    ExternalContactLookupAPI.lookup.mockResolvedValue(
      answer(1, { status: 'error', data: null, error_code: 'timeout' })
    );
    const { lookup, scope } = setup();
    await flushPromises();

    expect(lookup.status.value).toBe('error');
    expect(lookup.errorCode.value).toBe('timeout');
    scope.stop();
  });

  it('goes back to idle when the integration was turned off (404)', async () => {
    ExternalContactLookupAPI.lookup.mockRejectedValue({
      response: { status: 404 },
    });
    const { lookup, scope } = setup();
    await flushPromises();

    expect(lookup.status.value).toBe('idle');
    expect(lookup.result.value).toBeNull();
    scope.stop();
  });

  it('shows a generic error when the request fails', async () => {
    ExternalContactLookupAPI.lookup.mockRejectedValue({
      response: { status: 500 },
    });
    const { lookup, scope } = setup();
    await flushPromises();

    expect(lookup.status.value).toBe('error');
    expect(lookup.errorCode.value).toBe('request_failed');
    scope.stop();
  });

  it('clears everything when the integration is turned off', async () => {
    ExternalContactLookupAPI.lookup.mockResolvedValue(answer(1));
    const { lookup, refs, scope } = setup();
    await flushPromises();

    refs.enabled.value = false;
    await flushPromises();
    expect(lookup.status.value).toBe('idle');
    expect(lookup.result.value).toBeNull();
    scope.stop();
  });
});
