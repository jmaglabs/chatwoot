import { flushPromises } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { isMissingFileError, reloadOnMissingFile } from '../staleBuild';

const missingFile = () =>
  Promise.reject(
    new TypeError(
      'Failed to fetch dynamically imported module: /vite/assets/Page-old.js'
    )
  );

const Home = { template: '<div />' };

const setup = ({ inCall = false, component = missingFile } = {}) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: Home },
      { path: '/agents', name: 'agents', component },
      { path: '/other', component: missingFile },
    ],
  });
  const options = {
    isInCall: () => inCall,
    onInCall: vi.fn(),
    onFail: vi.fn(),
  };
  reloadOnMissingFile(router, options);
  return { router, options };
};

const open = async (router, path) => {
  await router.push(path).catch(() => {});
  await flushPromises();
};

describe('staleBuild', () => {
  let assign;

  beforeEach(() => {
    window.sessionStorage.clear();
    assign = vi.fn();
    vi.stubGlobal('location', { assign });
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ ok: true }));
  });

  afterEach(() => vi.unstubAllGlobals());

  it('knows the message of each browser', () => {
    [
      'Failed to fetch dynamically imported module: /a.js',
      'Importing a module script failed.',
      "'text/html' is not a valid JavaScript MIME type.",
      'error loading dynamically imported module: /a.js',
      'Unable to preload CSS for /vite/assets/a.css',
    ].forEach(message =>
      expect(isMissingFileError(new Error(message))).toBe(true)
    );
    expect(isMissingFileError(new Error('Network Error'))).toBe(false);
    expect(isMissingFileError(undefined)).toBe(false);
  });

  it('loads the address in full when the file of the screen is gone', async () => {
    const { router, options } = setup();
    await open(router, '/agents?tab=a');

    expect(assign).toHaveBeenCalledWith('/agents?tab=a');
    expect(options.onFail).not.toHaveBeenCalled();
  });

  it('does not loop when the screen still fails after the reload', async () => {
    const { router, options } = setup();
    await open(router, '/agents');
    await open(router, '/agents');

    expect(assign).toHaveBeenCalledTimes(1);
    expect(options.onFail).toHaveBeenCalledTimes(1);
  });

  it('still reloads for another screen', async () => {
    const { router } = setup();
    await open(router, '/agents');
    await open(router, '/other');

    expect(assign).toHaveBeenLastCalledWith('/other');
  });

  it('keeps the app open without a connection', async () => {
    fetch.mockRejectedValue(new TypeError('Load failed'));
    const { router, options } = setup();
    await open(router, '/agents');

    expect(assign).not.toHaveBeenCalled();
    expect(options.onFail).toHaveBeenCalled();
  });

  it('does not reload during a call', async () => {
    const { router, options } = setup({ inCall: true });
    await open(router, '/agents');

    expect(assign).not.toHaveBeenCalled();
    expect(options.onInCall).toHaveBeenCalled();
  });

  it('leaves other errors alone', async () => {
    const { router, options } = setup({
      component: () => Promise.reject(new Error('boom')),
    });
    await open(router, '/agents');

    expect(assign).not.toHaveBeenCalled();
    expect(options.onFail).not.toHaveBeenCalled();
  });
});
