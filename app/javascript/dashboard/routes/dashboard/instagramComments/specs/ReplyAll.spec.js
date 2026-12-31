import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import InstagramCommentReplyAllAPI from 'dashboard/api/instagramCommentReplyAll';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import ReplyAll from '../components/ReplyAll.vue';

withFullI18n('pt_BR');
HTMLDialogElement.prototype.showModal = function showModal() {
  this.setAttribute('open', '');
};
HTMLDialogElement.prototype.close = function close() {
  this.removeAttribute('open');
};

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/instagramCommentReplyAll', () => ({
  default: { get: vi.fn(), start: vi.fn(), cancel: vi.fn() },
}));

const estimate = (extra = {}) => ({
  count: 3,
  comments: 5,
  left_out: 1,
  total_cents: 2.5,
  cap_cents: 5,
  remaining_cents: null,
  over_budget: false,
  model: 'modelo-teste',
  problem: null,
  ...extra,
});
const run = (extra = {}) => ({
  inbox_id: 3,
  status: 'running',
  total: 4,
  processed: 1,
  answered: 1,
  for_you: 0,
  failed: 0,
  waiting: 0,
  stopped: null,
  skip_reason: null,
  error_code: null,
  cost_cents: 1,
  finished_at: null,
  ...extra,
});
const finished = (extra = {}) =>
  run({
    status: 'ok',
    processed: 4,
    answered: 3,
    waiting: 1,
    finished_at: 1766000000,
    ...extra,
  });
const answer = (data = {}) => ({
  data: { estimate: estimate(), run: null, ...data },
});

let wrapper;
const mountIt = async (data = {}) => {
  InstagramCommentReplyAllAPI.get.mockResolvedValue(answer(data));
  wrapper = mount(ReplyAll, {
    props: {
      inboxId: 3,
      inboxes: [
        { id: 3, label: 'Loja (@loja)' },
        { id: 5, label: 'Facebook (Loja Azul)' },
      ],
    },
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        TeleportWithDirection: { template: '<div><slot /></div>' },
      },
    },
    attachTo: document.body,
  });
  await flushPromises();
  return wrapper;
};
const open = async () => {
  wrapper.vm.open();
  await flushPromises();
};
const byTest = name => wrapper.find(`[data-testid="${name}"]`);
const dialog = () => wrapper.find('dialog[open]');
const confirmButton = () => dialog().find('button[type="submit"]');
const confirm = async () => {
  await dialog().find('form').trigger('submit');
  await flushPromises();
};

describe('ReplyAll', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    localStorage.clear();
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('shows how many and what it costs, and only then starts', async () => {
    await mountIt();
    expect(byTest('reply-all-run').exists()).toBe(false);
    await open();
    expect(byTest('reply-all-count').text()).toContain('3');
    expect(byTest('reply-all-threads').text()).toContain('5');
    expect(byTest('reply-all-left-out').exists()).toBe(true);
    expect(byTest('reply-all-cost').text()).toContain('modelo-teste');
    expect(byTest('reply-all-cost').text()).toContain('US$');
    expect(InstagramCommentReplyAllAPI.start).not.toHaveBeenCalled();

    InstagramCommentReplyAllAPI.start.mockResolvedValue(
      answer({ run: run({ total: 3, processed: 0 }) })
    );
    await confirm();
    expect(InstagramCommentReplyAllAPI.start).toHaveBeenCalledWith({
      inboxId: 3,
      count: 3,
    });
    expect(dialog().exists()).toBe(false);
    expect(byTest('reply-all-text').text()).toContain('0 de 3');
  });

  it('cannot start with the agent off, and leads to it', async () => {
    await mountIt({ estimate: estimate({ problem: 'agent_off' }) });
    await open();
    expect(confirmButton().attributes('disabled')).toBeDefined();
    expect(wrapper.getComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ai_comment_agent',
    });
    await confirm();
    expect(InstagramCommentReplyAllAPI.start).not.toHaveBeenCalled();
  });

  it('says what is wrong with the AI and where to fix it', async () => {
    await mountIt({ estimate: estimate({ problem: 'unauthorized' }) });
    await open();
    expect(byTest('reply-all-problem').text().length).toBeGreaterThan(20);
    expect(byTest('reply-all-problem').text()).toMatch(
      /Testar conexão|Test connection|RETEST/
    );
    expect(wrapper.getComponent(RouterLinkStub).props('to')).toEqual({
      name: 'settings_ai',
    });
    wrapper.unmount();

    await mountIt({ estimate: estimate({ problem: 'send_paused' }) });
    await open();
    expect(byTest('reply-all-problem').exists()).toBe(true);
    expect(byTest('reply-all-fix').exists()).toBe(false);
  });

  it('has nothing to start without a comment to answer', async () => {
    await mountIt({ estimate: estimate({ count: 0, comments: 0 }) });
    await open();
    expect(byTest('reply-all-cost').exists()).toBe(false);
    expect(confirmButton().attributes('disabled')).toBeDefined();
  });

  it('keeps the dialog open with the reason of a refusal', async () => {
    await mountIt();
    await open();
    InstagramCommentReplyAllAPI.start.mockRejectedValue({
      response: { data: { error: 'A quantidade mudou.' } },
    });
    await confirm();
    expect(byTest('reply-all-error').text()).toBe('A quantidade mudou.');
    expect(dialog().exists()).toBe(true);
  });

  it('follows a run and can stop it', async () => {
    vi.useFakeTimers();
    await mountIt({ run: run() });
    expect(byTest('reply-all-text').text()).toContain('1 de 4');
    expect(wrapper.find('[role="progressbar"]').attributes()).toMatchObject({
      'aria-valuenow': '25',
    });
    InstagramCommentReplyAllAPI.get.mockClear();
    await vi.advanceTimersByTimeAsync(5000);
    expect(InstagramCommentReplyAllAPI.get).toHaveBeenCalledTimes(1);

    InstagramCommentReplyAllAPI.cancel.mockResolvedValue(
      answer({
        run: finished({ stopped: 'cancelled', skip_reason: 'cancelled' }),
      })
    );
    await byTest('reply-all-stop').trigger('click');
    await flushPromises();
    expect(InstagramCommentReplyAllAPI.cancel).toHaveBeenCalledWith({
      inboxId: 3,
    });
    expect(byTest('reply-all-note').text()).toContain('cancelada');
  });

  it('names the inbox of a run that goes on somewhere else', async () => {
    await mountIt({ run: run({ inbox_id: 5, waiting: 2 }) });
    expect(byTest('reply-all-text').text()).toContain('Facebook (Loja Azul)');
    expect(byTest('reply-all-for-you').exists()).toBe(false);
  });

  it('shows what stayed for the person, until dismissed', async () => {
    await mountIt({ run: finished() });
    expect(byTest('reply-all-text').text()).toContain('3');
    expect(byTest('reply-all-for-you').text()).toContain('precisa de você');
    await byTest('reply-all-show-for-you').trigger('click');
    expect(wrapper.emitted('showForYou')).toHaveLength(1);
    await byTest('reply-all-dismiss').trigger('click');
    expect(byTest('reply-all-run').exists()).toBe(false);
    wrapper.unmount();

    await mountIt({ run: finished() });
    expect(byTest('reply-all-run').exists()).toBe(false);
  });

  it('says why it stopped before the end', async () => {
    await mountIt({
      run: finished({ stopped: 'no_answer', failed: 2 }),
    });
    expect(byTest('reply-all-note').text()).toBe(
      'Parou antes do fim: falhou várias vezes seguidas. 2 respostas não foram publicadas por causa de um erro.'
    );
    expect(byTest('reply-all-run').classes()).toContain('bg-n-amber-3');
  });

  it('reads again when somebody answers one of the inbox', async () => {
    await mountIt({ run: finished() });
    vi.useFakeTimers();
    InstagramCommentReplyAllAPI.get.mockClear();
    emitter.emit(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, { inbox_id: 9 });
    await vi.advanceTimersByTimeAsync(2000);
    expect(InstagramCommentReplyAllAPI.get).not.toHaveBeenCalled();
    emitter.emit(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, { inbox_id: 3 });
    await vi.advanceTimersByTimeAsync(2000);
    expect(InstagramCommentReplyAllAPI.get).toHaveBeenCalledTimes(1);
  });
});
