import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import TryIt from '../TryIt.vue';

const operation = method => ({
  id: 'rota',
  method,
  path: '/contas/{account_id}/notas',
  summary: 'Notas',
  access: ['USER'],
  parameters: [{ name: 'account_id', in: 'path', schema: { type: 'integer' } }],
  body: null,
  responses: [],
});

const mountTest = (method, token = 'segredo') =>
  mount(TryIt, {
    props: {
      doc: {},
      operation: operation(method),
      base: 'https://exemplo.com.br',
    },
    global: {
      provide: { token: ref(token), accountId: ref('1') },
    },
  });

describe('TryIt', () => {
  beforeEach(() => {
    HTMLDialogElement.prototype.showModal = vi.fn();
    HTMLDialogElement.prototype.close = vi.fn();
    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async () => new Response(null))
    );
  });
  afterEach(() => vi.unstubAllGlobals());

  it('asks for the token before it calls', async () => {
    const wrapper = mountTest('get', '');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.find('[role="alert"]').text()).toContain('MISSING');
    expect(fetch).not.toHaveBeenCalled();
  });

  it('reads right away', async () => {
    const wrapper = mountTest('get');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(fetch).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-testid="api-try-result"]').exists()).toBe(true);
  });

  it.each(['post', 'put', 'patch', 'delete'])(
    'calls %s only after the confirmation, and keeps the token out of storage',
    async method => {
      const wrapper = mountTest(method);
      await wrapper.find('form').trigger('submit');
      await flushPromises();

      expect(HTMLDialogElement.prototype.showModal).toHaveBeenCalled();
      expect(fetch).not.toHaveBeenCalled();

      await wrapper
        .find('[data-testid="api-try-confirm-send"]')
        .trigger('click');
      await flushPromises();

      expect(fetch).toHaveBeenCalledTimes(1);
      const stored = JSON.stringify([
        { ...localStorage },
        { ...sessionStorage },
        document.cookie,
      ]);
      expect(stored).not.toContain('segredo');
    }
  );
});
