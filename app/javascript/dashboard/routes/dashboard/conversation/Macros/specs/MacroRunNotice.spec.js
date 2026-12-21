import { flushPromises, mount } from '@vue/test-utils';
import MacroRunsAPI from 'dashboard/api/macroRuns';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import MacroRunNotice from '../MacroRunNotice.vue';

const alert = vi.hoisted(() => vi.fn());

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/macroRuns', () => ({
  default: { getWaiting: vi.fn(), cancel: vi.fn() },
}));
vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal()),
  useI18n: () => ({
    t: (key, params) => [key, ...Object.values(params || {})].join(' '),
    locale: { value: 'pt_BR' },
  }),
}));

const NOW = new Date(2026, 11, 21, 10, 0);

const run = (overrides = {}) => ({
  id: 5,
  macro_id: 7,
  macro_name: 'Fechar sem resposta',
  started_by: 'Ana',
  wake_at: new Date(2026, 11, 21, 12, 30).getTime() / 1000,
  ...overrides,
});

const waiting = (...runs) =>
  MacroRunsAPI.getWaiting.mockResolvedValue({ data: { payload: runs } });

let wrapper;
const mountNotice = async (conversationId = 42) => {
  wrapper = mount(MacroRunNotice, { props: { conversationId } });
  await flushPromises();
};
const notices = () => wrapper.findAll('[data-testid="macro-run-notice"]');

describe('Macro em espera na conversa', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers({ now: NOW, toFake: ['Date'] });
    waiting(run());
    MacroRunsAPI.cancel.mockResolvedValue({});
  });

  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('tells which macro waits, until when and who started it', async () => {
    await mountNotice();

    expect(MacroRunsAPI.getWaiting).toHaveBeenCalledWith(42);
    const text = notices()[0].text();
    expect(text).toContain('Fechar sem resposta');
    expect(text).toContain('MACROS.SILENCE.WAITS_UNTIL 12:30');
    expect(text).toContain('MACROS.SILENCE.STARTED_BY Ana');
  });

  it('shows the day when it is not today', async () => {
    waiting(run({ wake_at: new Date(2026, 11, 23, 9, 5).getTime() / 1000 }));
    await mountNotice();

    expect(notices()[0].text()).toContain(
      'MACROS.SILENCE.DAY_AND_TIME 23/12 09:05'
    );
  });

  it('shows nothing without a waiting macro or when the request fails', async () => {
    waiting();
    await mountNotice();
    expect(notices()).toHaveLength(0);
    wrapper.unmount();

    MacroRunsAPI.getWaiting.mockRejectedValue(new Error());
    await mountNotice();
    expect(notices()).toHaveLength(0);
  });

  it('cancels only the chosen macro', async () => {
    waiting(run(), run({ id: 6, macro_name: 'Outra', started_by: null }));
    await mountNotice();
    expect(notices()[1].text()).not.toContain('STARTED_BY');

    waiting(run());
    await notices()[1]
      .find('[data-testid="macro-run-cancel"]')
      .trigger('click');
    await flushPromises();

    expect(MacroRunsAPI.cancel).toHaveBeenCalledWith(42, 6);
    expect(alert).toHaveBeenCalledWith('MACROS.SILENCE.CANCELLED');
    expect(notices()).toHaveLength(1);
  });

  it('keeps the line when the cancel fails', async () => {
    MacroRunsAPI.cancel.mockRejectedValue(new Error());
    await mountNotice();
    await wrapper.find('[data-testid="macro-run-cancel"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('MACROS.ERROR');
    expect(notices()).toHaveLength(1);
  });

  it('follows the live events of this conversation only', async () => {
    waiting();
    await mountNotice();
    emitter.emit(BUS_EVENTS.MACRO_RUN_UPDATED, { conversation_id: 99 });
    expect(MacroRunsAPI.getWaiting).toHaveBeenCalledTimes(1);

    waiting(run());
    emitter.emit(BUS_EVENTS.MACRO_RUN_UPDATED, { conversation_id: 42 });
    await flushPromises();
    expect(notices()).toHaveLength(1);

    waiting();
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    await flushPromises();
    expect(notices()).toHaveLength(0);
  });

  it('does not show the macro of the conversation left behind', async () => {
    let answerFirst;
    MacroRunsAPI.getWaiting.mockReturnValueOnce(
      new Promise(resolve => {
        answerFirst = resolve;
      })
    );
    await mountNotice(1);
    waiting();
    await wrapper.setProps({ conversationId: 2 });
    answerFirst({ data: { payload: [run()] } });
    await flushPromises();

    expect(notices()).toHaveLength(0);
  });
});
