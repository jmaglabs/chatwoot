import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import BackgroundWorksAPI from 'dashboard/api/backgroundWorks';
import InboxBackgroundWork from '../InboxBackgroundWork.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/api/backgroundWorks', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

const LEARNING = {
  key: 'ai-2',
  type: 'ai',
  kind: 'self_learning',
  only: null,
  state: 'running',
  done: 673,
  total: 2922,
  failed: 0,
};
const PENDING = {
  key: 'ai-1',
  type: 'ai',
  kind: 'pending_analysis',
  only: null,
  state: 'done',
  done: 5,
  total: 8,
  failed: 3,
};

const answer = (items, available = true) =>
  BackgroundWorksAPI.get.mockResolvedValue({ data: { available, items } });

let wrapper;
const render = async () => {
  wrapper = mount(InboxBackgroundWork, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const later = async ms => {
  vi.advanceTimersByTime(ms);
  await flushPromises();
};

describe('InboxBackgroundWork', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    localStorage.clear();
    BackgroundWorksAPI.get.mockReset();
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('shows how far each work got, as in the Curador', async () => {
    answer([LEARNING, PENDING]);
    await render();

    const running = wrapper.find('[data-work="ai-2"]');
    expect(running.text()).toContain('Aprender e avaliar');
    expect(running.text()).toContain('Lendo as conversas: 673 de 2.922');
    expect(running.find('[data-work-percent]').text()).toBe('23%');
    expect(
      running.find('[role="progressbar"]').attributes('aria-valuenow')
    ).toBe('23');
    expect(running.find('[data-work-dismiss]').exists()).toBe(false);

    const ended = wrapper.find('[data-work="ai-1"]');
    expect(ended.text()).toContain('Procurar pendências');
    expect(ended.text()).toContain('Concluído: 5 de 8 conversas');
    expect(ended.text()).toContain('3 com erro');
    expect(ended.text()).toContain('Ver pendências');
    expect(ended.find('[role="progressbar"]').exists()).toBe(false);
  });

  it('shows no card with nothing going on, and looks again later', async () => {
    answer([]);
    await render();
    expect(wrapper.find('[data-background-work]').exists()).toBe(false);

    answer([LEARNING]);
    await later(59000);
    expect(BackgroundWorksAPI.get).toHaveBeenCalledTimes(1);
    await later(1000);
    expect(wrapper.find('[data-work="ai-2"]').exists()).toBe(true);
  });

  it('follows a work until it ends', async () => {
    answer([LEARNING]);
    await render();
    answer([{ ...LEARNING, done: 2922, state: 'done' }]);
    await later(5000);
    expect(wrapper.text()).toContain('Concluído: 2.922 de 2.922 conversas');
    await later(5000);
    expect(BackgroundWorksAPI.get).toHaveBeenCalledTimes(2);
  });

  it('keeps closed the one that was closed', async () => {
    answer([PENDING]);
    await render();
    await wrapper.find('[data-work-dismiss]').trigger('click');
    expect(wrapper.find('[data-background-work]').exists()).toBe(false);
    wrapper.unmount();
    await render();
    expect(wrapper.find('[data-background-work]').exists()).toBe(false);
  });

  it('stops asking for a person who sees none of these', async () => {
    answer([], false);
    await render();
    await later(600000);
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(BackgroundWorksAPI.get).toHaveBeenCalledTimes(1);
  });

  it('keeps what is on screen and asks again when the network fails', async () => {
    answer([LEARNING]);
    await render();
    BackgroundWorksAPI.get.mockRejectedValueOnce(new Error('network'));
    await later(5000);
    expect(wrapper.find('[data-work="ai-2"]').exists()).toBe(true);
    await later(5000);
    expect(BackgroundWorksAPI.get).toHaveBeenCalledTimes(3);
  });

  it('does not ask while the tab is hidden, and does when it is back', async () => {
    answer([LEARNING]);
    await render();
    const hidden = vi.spyOn(document, 'hidden', 'get').mockReturnValue(true);
    await later(60000);
    expect(BackgroundWorksAPI.get).toHaveBeenCalledTimes(1);
    hidden.mockReturnValue(false);
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(BackgroundWorksAPI.get).toHaveBeenCalledTimes(2);
    hidden.mockRestore();
  });
});
