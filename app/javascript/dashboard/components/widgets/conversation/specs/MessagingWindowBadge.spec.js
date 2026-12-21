import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { createI18n } from 'vue-i18n';
import { createStore } from 'vuex';
import MessagingWindowBadge from '../MessagingWindowBadge.vue';
import conversationTexts from 'dashboard/i18n/locale/pt_BR/conversation.json';

const NOW = new Date('2026-12-18T15:00:00Z');
const HOUR = 3600;
const inSeconds = seconds => Math.floor(NOW.getTime() / 1000) + seconds;

const updateMessagingWindow = vi.fn();

const buildConversation = messagingWindow => ({
  id: 12,
  messaging_window: {
    status: 'open',
    expires_at: inSeconds(5 * HOUR + 12 * 60),
    show_info: true,
    free_entry_point: { status: 'none' },
    ...messagingWindow,
  },
});

let wrapper;
const mountBadge = (messagingWindow, props = {}) => {
  wrapper?.unmount();
  wrapper = mount(MessagingWindowBadge, {
    attachTo: document.body,
    props: {
      conversation: buildConversation(messagingWindow),
      canPickTemplate: true,
      policyLink: 'https://example.com/rule',
      ...props,
    },
    global: {
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
      directives: {
        tooltip: (el, { value }) => el.setAttribute('data-tooltip', value),
      },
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
  return wrapper;
};

const find = id => wrapper.find(`[data-test-id="${id}"]`);
const badge = () => find('window-badge');
const details = () => find('window-details');
const openDetails = async () => {
  await badge().trigger('click');
  await nextTick();
  await nextTick();
};
const EXPIRED = { status: 'expired', expires_at: inSeconds(-60) };

describe('MessagingWindowBadge', () => {
  beforeEach(() => {
    vi.useFakeTimers({ now: NOW });
    updateMessagingWindow.mockClear();
  });

  afterEach(() => {
    wrapper?.unmount();
    wrapper = null;
    vi.useRealTimers();
  });

  it('shows only the hours left, with the whole sentence on hover and for screen readers', () => {
    mountBadge();

    expect(badge().text()).toBe('5 h');
    expect(badge().attributes('data-tooltip')).toContain(
      'Janela aberta. Termina em 5 h 12 min'
    );
    expect(badge().attributes('aria-label')).toContain('5 h. Janela aberta');
    expect(details().exists()).toBe(false);
    expect(updateMessagingWindow).not.toHaveBeenCalled();
  });

  it.each([
    [24 * HOUR, '24 h', false],
    [HOUR + 1, '1 h', false],
    [HOUR, '1 h', true],
    [59 * 60, '59 min', true],
    [45, '< 1 min', true],
  ])('with %s seconds left shows "%s"', (seconds, text, isAmber) => {
    mountBadge({ expires_at: inSeconds(seconds) });

    expect(badge().text()).toBe(text);
    expect(badge().classes('text-n-amber-11')).toBe(isAmber);
  });

  it('opens the details with a click and closes them with Escape', async () => {
    mountBadge();
    await openDetails();

    expect(details().text()).toContain('Janela aberta');
    expect(details().text()).toContain('Termina em 5 h 12 min');
    expect(find('window-pick-template').exists()).toBe(false);
    expect(badge().attributes('aria-expanded')).toBe('true');
    expect(document.activeElement).toBe(details().element);

    document.dispatchEvent(
      new KeyboardEvent('keydown', { code: 'Escape', key: 'Escape' })
    );
    await nextTick();
    expect(badge().attributes('aria-expanded')).toBe('false');
    expect(document.activeElement).toBe(badge().element);
  });

  it('counts down and closes by itself, for the whole screen', async () => {
    mountBadge({ expires_at: inSeconds(90) });
    expect(badge().text()).toBe('1 min');
    expect(wrapper.find('[role="status"]').text()).toBe('');

    vi.advanceTimersByTime(90 * 1000);
    await nextTick();
    expect(badge().text()).toBe('Janela fechada');
    expect(wrapper.find('[role="status"]').text()).toContain(
      'Janela de atendimento encerrada'
    );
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
    mountBadge(EXPIRED);
    expect(badge().text()).toBe('Janela fechada');

    await wrapper.setProps({
      conversation: buildConversation({ expires_at: inSeconds(24 * HOUR) }),
    });
    expect(badge().text()).toBe('24 h');
  });

  it('explains a closed window and offers a template', async () => {
    mountBadge(EXPIRED);
    await openDetails();

    expect(details().text()).toContain('modelo aprovado pela Meta');
    expect(details().find('a').attributes('href')).toBe(
      'https://example.com/rule'
    );

    await find('window-pick-template').trigger('click');
    expect(wrapper.emitted('pickTemplate')).toHaveLength(1);
    expect(badge().attributes('aria-expanded')).toBe('false');
  });

  it('has no template button for who cannot send one', async () => {
    mountBadge(EXPIRED, { canPickTemplate: false });
    await openDetails();

    expect(details().exists()).toBe(true);
    expect(find('window-pick-template').exists()).toBe(false);
  });

  it('explains a customer who never wrote', async () => {
    mountBadge({ status: 'never_opened', expires_at: null });
    expect(badge().text()).toBe('Janela fechada');

    await openDetails();
    expect(details().text()).toContain('ainda não escreveu nem ligou');
  });

  it('is shorter where the header has little room', () => {
    mountBadge(EXPIRED, { compact: true });

    expect(badge().text()).toBe('Fechada');
    expect(badge().attributes('aria-label')).toContain(
      'Janela de atendimento encerrada'
    );
  });

  it('hides the countdown but never the block when the Super Admin turns the info off', async () => {
    mountBadge({ show_info: false, expires_at: inSeconds(30) });
    expect(badge().exists()).toBe(false);

    vi.advanceTimersByTime(30 * 1000);
    await nextTick();
    expect(badge().text()).toBe('Janela fechada');
    expect(updateMessagingWindow).toHaveBeenCalledTimes(1);
  });

  it('keeps the ad period apart from the service window', async () => {
    mountBadge({
      ...EXPIRED,
      free_entry_point: {
        status: 'active',
        expires_at: inSeconds(52 * HOUR),
        expiry_from_meta: true,
      },
    });
    await openDetails();

    expect(badge().text()).toBe('Janela fechada');
    expect(find('window-ad').text()).toContain('2 d 4 h');
    expect(find('window-ad').text()).toContain('Não libera mensagem livre');
    expect(find('window-ad').text()).not.toContain('estimado');
  });

  it('says when the end of the ad period is an estimate or is not confirmed', async () => {
    mountBadge({
      free_entry_point: {
        status: 'active',
        expires_at: inSeconds(HOUR),
        expiry_from_meta: false,
      },
    });
    await openDetails();
    expect(find('window-ad').text()).toContain('prazo estimado');

    mountBadge({ free_entry_point: { status: 'waiting' } });
    await openDetails();
    expect(find('window-ad').text()).toContain('ainda não foi confirmado');

    mountBadge();
    await openDetails();
    expect(find('window-ad').exists()).toBe(false);
  });
});
