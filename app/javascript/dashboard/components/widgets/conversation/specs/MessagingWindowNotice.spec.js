import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { createI18n } from 'vue-i18n';
import { createStore } from 'vuex';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import MessagingWindowNotice from '../MessagingWindowNotice.vue';
import conversationTexts from 'dashboard/i18n/locale/pt_BR/conversation.json';

vi.mock('dashboard/composables/useNarrowTouchScreen', async () => {
  const { ref } = await import('vue');
  const narrow = ref(false);
  return { useNarrowTouchScreen: () => narrow };
});

const NOW = new Date('2026-12-18T15:00:00Z');
const HOUR = 3600;
const inSeconds = seconds => Math.floor(NOW.getTime() / 1000) + seconds;

const updateMessagingWindow = vi.fn();

const mountNotice = (messagingWindow, props = {}) =>
  mount(MessagingWindowNotice, {
    props: {
      conversation: {
        id: 12,
        messaging_window: {
          status: 'open',
          expires_at: inSeconds(5 * HOUR + 12 * 60),
          show_info: true,
          free_entry_point: { status: 'none' },
          ...messagingWindow,
        },
      },
      canPickTemplate: true,
      ...props,
    },
    global: {
      plugins: [
        createStore({
          actions: {
            updateMessagingWindow: (_, payload) =>
              updateMessagingWindow(payload),
          },
        }),
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: conversationTexts },
        }),
      ],
    },
  });

const open = wrapper => wrapper.find('[data-test-id="window-open"]');
const closed = wrapper => wrapper.find('[data-test-id="window-closed"]');
const ad = wrapper => wrapper.find('[data-test-id="window-ad"]');

describe('MessagingWindowNotice', () => {
  beforeEach(() => {
    vi.useFakeTimers({ now: NOW });
    updateMessagingWindow.mockClear();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('shows the time left and the end of an open window', () => {
    const wrapper = mountNotice();

    expect(open(wrapper).text()).toContain('Janela aberta');
    expect(open(wrapper).text()).toContain('5 h 12 min');
    expect(closed(wrapper).exists()).toBe(false);
    expect(updateMessagingWindow).not.toHaveBeenCalled();
  });

  it('counts down and closes by itself, for the whole screen', async () => {
    const wrapper = mountNotice({ expires_at: inSeconds(90) });
    expect(open(wrapper).text()).toContain('em 1 min');

    vi.advanceTimersByTime(45 * 1000);
    await nextTick();
    expect(open(wrapper).text()).toContain('menos de 1 min');

    vi.advanceTimersByTime(45 * 1000);
    await nextTick();
    expect(closed(wrapper).text()).toContain('Janela de atendimento encerrada');
    expect(updateMessagingWindow).toHaveBeenCalledTimes(1);
    expect(updateMessagingWindow).toHaveBeenCalledWith(
      expect.objectContaining({
        conversationIds: [12],
        canReply: false,
        messagingWindow: expect.objectContaining({ status: 'expired' }),
      })
    );
  });

  it('opens again when the server sends a new end', async () => {
    const wrapper = mountNotice({
      status: 'expired',
      expires_at: inSeconds(-60),
    });
    expect(closed(wrapper).exists()).toBe(true);

    await wrapper.setProps({
      conversation: {
        id: 12,
        messaging_window: {
          status: 'open',
          expires_at: inSeconds(24 * HOUR),
          show_info: true,
        },
      },
    });
    expect(open(wrapper).text()).toContain('1 d 0 h');
  });

  it('offers a template when the window is closed', async () => {
    const wrapper = mountNotice({
      status: 'expired',
      expires_at: inSeconds(-60),
    });
    expect(closed(wrapper).text()).toContain('modelo aprovado pela Meta');

    await wrapper.find('button').trigger('click');
    expect(wrapper.emitted('pickTemplate')).toHaveLength(1);

    await wrapper.setProps({ canPickTemplate: false });
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('explains a customer who never wrote', () => {
    const wrapper = mountNotice({ status: 'never_opened', expires_at: null });
    expect(closed(wrapper).text()).toContain('ainda não escreveu nem ligou');
  });

  it('hides the countdown but never the block when the Super Admin turns the info off', () => {
    expect(open(mountNotice({ show_info: false })).exists()).toBe(false);
    expect(
      closed(mountNotice({ show_info: false, status: 'expired' })).exists()
    ).toBe(true);
  });

  it('keeps the ad period apart from the service window', () => {
    const period = {
      status: 'active',
      expires_at: inSeconds(52 * HOUR),
      expiry_from_meta: true,
    };
    const wrapper = mountNotice({
      status: 'expired',
      expires_at: inSeconds(-60),
      free_entry_point: period,
    });

    expect(closed(wrapper).exists()).toBe(true);
    expect(ad(wrapper).text()).toContain('2 d 4 h');
    expect(ad(wrapper).text()).toContain('Não libera mensagem livre');
    expect(ad(wrapper).text()).not.toContain('estimado');
  });

  it('says when the end of the ad period is an estimate or is not confirmed', () => {
    const estimated = mountNotice({
      free_entry_point: {
        status: 'active',
        expires_at: inSeconds(HOUR),
        expiry_from_meta: false,
      },
    });
    expect(ad(estimated).text()).toContain('prazo estimado');

    const waiting = mountNotice({ free_entry_point: { status: 'waiting' } });
    expect(ad(waiting).text()).toContain('ainda não foi confirmado');

    expect(ad(mountNotice()).exists()).toBe(false);
  });
});

describe('MessagingWindowNotice on a phone', () => {
  const narrowTouch = useNarrowTouchScreen();

  beforeEach(() => {
    vi.useFakeTimers({ now: NOW });
    narrowTouch.value = true;
  });

  afterEach(() => {
    narrowTouch.value = false;
    vi.useRealTimers();
  });

  it('shows the open window in one short line, with the full text on hold', () => {
    const wrapper = mountNotice();

    expect(open(wrapper).text()).toContain('Janela aberta');
    expect(open(wrapper).text()).toContain('termina em 5 h 12 min');
    expect(open(wrapper).attributes('title')).toContain('5 h 12 min');
    const notice = wrapper.get('[data-test-id="window-notice"]');
    expect(notice.classes()).not.toContain('pe-14');
  });

  it('keeps the closed window notice with its actions', () => {
    const wrapper = mountNotice({
      status: 'expired',
      expires_at: inSeconds(-60),
    });

    expect(closed(wrapper).exists()).toBe(true);
    expect(open(wrapper).exists()).toBe(false);
  });
});
