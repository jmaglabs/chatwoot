import macroRuns from '../macroRuns';

describe('#macroRunsAPI', () => {
  const { axios: originalAxios } = window;

  beforeEach(() => {
    window.axios = { get: vi.fn(), post: vi.fn() };
  });
  afterEach(() => {
    window.axios = originalAxios;
  });

  it('lists and cancels the waiting macros of a conversation', () => {
    macroRuns.getWaiting(42);
    macroRuns.cancel(42, 5);

    expect(window.axios.get).toHaveBeenCalledWith(
      '/api/v1/conversations/42/macro_runs'
    );
    expect(window.axios.post).toHaveBeenCalledWith(
      '/api/v1/conversations/42/macro_runs/5/cancel'
    );
  });
});
