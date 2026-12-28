import { flushPromises, mount } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import CallLogsAPI from 'dashboard/api/callLogs';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { dialerRequest } from 'dashboard/composables/useTwilioDialer';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { resetTwilioVoiceCallState } from 'dashboard/composables/useTwilioVoiceCall';
import { WHATSAPP_VOICE_CALL_EVENTS } from 'dashboard/composables/useWhatsappVoiceCall';
import { emitter } from 'shared/helpers/mitt';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import CallLogPage from '../CallLogPage.vue';

withFullI18n('pt_BR');
// jsdom has no dialog methods: the window of a phone call is a <dialog>.
HTMLDialogElement.prototype.showModal = function showModal() {
  this.setAttribute('open', '');
};
HTMLDialogElement.prototype.close = function close() {
  this.removeAttribute('open');
  this.dispatchEvent(new Event('close'));
};
vi.mock('dashboard/composables/usePolicy');
// Zero, as in a browser before the first measure, shows the table.
const listWidth = vi.hoisted(() => ({ value: 0 }));
vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useElementSize: () => ({ width: listWidth }),
}));

// Fictitious people and numbers only.
const call = (attributes = {}) => ({
  id: 'whatsapp-1',
  call_id: 1,
  display_id: 12,
  source: 'whatsapp',
  direction: 'inbound',
  situation: 'answered',
  contact: { id: 7, name: 'Maria Souza', phone_number: '+5511900001111' },
  number: '+5511900001111',
  conversation_id: 42,
  inbox: {
    id: 3,
    name: 'WhatsApp Vendas',
    channel_type: 'Channel::Whatsapp',
    provider: 'whatsapp_cloud',
  },
  agent: { id: 5, name: 'Ana Lima' },
  created_at: 1766000000,
  duration_seconds: 75,
  recording: 'ready',
  recording_parts: 1,
  transcript: 'off',
  ...attributes,
});
const missed = call({
  id: 'twilio-1',
  display_id: 11,
  source: 'twilio',
  situation: 'missed',
  contact: null,
  number: '+5521900002222',
  conversation_id: null,
  agent: null,
  duration_seconds: null,
  recording: null,
  transcript: null,
});
const video = call({
  id: 'video-1',
  display_id: 10,
  source: 'video',
  direction: 'outbound',
  recording: 'unsupported',
  transcript: 'unsupported',
});

const answer = (payload, totals = {}) => ({
  data: {
    payload,
    meta: {
      current_page: 1,
      per_page: 25,
      total_count: payload.length,
      totals: {
        total: payload.length,
        answered: 2,
        missed: 1,
        avg_duration: 75,
        ...totals,
      },
    },
    options: {
      inboxes: [{ id: 3, name: 'WhatsApp Vendas' }],
      agents: [{ id: 5, name: 'Ana Lima' }],
    },
  },
});

describe('CallLogPage', () => {
  let wrapper;
  let router;

  const page = name => ({ name, component: { template: '<div />' } });
  const visit = async (
    address,
    permissions = ['administrator', 'report_manage'],
    { inboxes = [], isDialerOn = true, denied = [] } = {}
  ) => {
    usePolicy.mockReturnValue({
      checkPermissions: asked => asked.some(one => permissions.includes(one)),
      shouldShow: () => isDialerOn,
      can: permission => !denied.includes(permission),
    });
    router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/accounts/:accountId/calls',
          name: 'call_log',
          component: CallLogPage,
        },
        { path: '/accounts/:accountId/report', ...page('call_reports') },
        {
          path: '/accounts/:accountId/conversations/:conversation_id',
          ...page('inbox_conversation'),
        },
        {
          path: '/accounts/:accountId/calls/conversations/:conversation_id',
          ...page('call_conversation'),
        },
        {
          path: '/accounts/:accountId/contacts/:contactId',
          ...page('contacts_edit'),
        },
      ],
    });
    await router.push(`/accounts/1${address}`);
    wrapper = mount(CallLogPage, {
      global: {
        plugins: [
          router,
          createStore({
            getters: {
              getUISettings: () => ({}),
              getCurrentAccountId: () => 1,
              getCurrentRole: () => 'administrator',
              getCurrentUser: () => ({}),
              'accounts/getAccount': () => () => ({}),
              'inboxes/getInboxes': () => inboxes,
            },
          }),
        ],
      },
    });
    await flushPromises();
  };
  const byTestId = id => wrapper.get(`[data-testid="${id}"]`);
  const rows = () => wrapper.findAll('tbody tr').map(row => row.text());
  const lastRequest = () => CallLogsAPI.get.mock.lastCall[0];
  const choose = async (filter, value) => {
    await byTestId(`call-log-filter-${filter}`).get('select').setValue(value);
    await flushPromises();
  };

  beforeEach(() => {
    listWidth.value = 0;
    vi.useFakeTimers({
      now: new Date('2026-12-18T15:00:00Z'),
      toFake: ['Date', 'setTimeout', 'clearTimeout'],
    });
    vi.spyOn(CallLogsAPI, 'get').mockResolvedValue(
      answer([call(), missed, video])
    );
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  it('shows the calls of every channel with what is known of each', async () => {
    await visit('/calls');

    const [whatsapp, twilio, videoCall] = rows();
    expect(whatsapp).toContain('Maria Souza');
    expect(whatsapp).toContain('+5511900001111');
    expect(whatsapp).toContain('Ligação recebida');
    expect(whatsapp).toContain('WhatsApp Vendas');
    expect(whatsapp).toContain('Atendida');
    expect(whatsapp).toContain('Ana Lima');
    expect(whatsapp).toContain('1:15');
    expect(whatsapp).toContain('Ouvir');
    expect(byTestId('call-log-open-recording').attributes('aria-label')).toBe(
      'Ouvir gravação da ligação #12'
    );
    expect(whatsapp).toContain('Transcrição desligada nesta caixa.');
    // Without a contact the number is the title, once.
    expect(twilio.split('+5521900002222')).toHaveLength(2);
    expect(twilio).toContain('Perdida');
    expect(twilio).not.toContain('Gravação');
    expect(videoCall).toContain('Chamada de vídeo');
    expect(videoCall).toContain('Chamada de vídeo não é gravada.');
  });

  it('has a column only for the number of the call, the first one', async () => {
    await visit('/calls');
    expect(wrapper.get('thead th').text()).toBe('Nº');
    const cells = wrapper
      .findAll('tbody tr')
      .map(row => row.findAll('td').map(cell => cell.text()));
    expect(cells.map(([number]) => number)).toEqual(['#12', '#11', '#10']);
    expect(cells.flatMap(([, ...others]) => others).join()).not.toContain('#');
  });

  describe('on a phone', () => {
    const cards = () => byTestId('call-log-cards').findAll('li');
    const daysShown = () =>
      wrapper.findAll('[data-testid="call-log-day"]').map(day => day.text());
    // 2026-12-18 15:00 UTC is "today" of these tests.
    const at = text => new Date(text).getTime() / 1000;

    beforeEach(() => {
      listWidth.value = 340;
    });

    it('shows each call in a short card, with one number only', async () => {
      CallLogsAPI.get.mockResolvedValue(
        answer([
          call({ created_at: at('2026-12-18T14:05:00') }),
          { ...missed, created_at: at('2026-12-18T09:30:00') },
        ])
      );
      await visit('/calls');
      expect(wrapper.find('table').exists()).toBe(false);
      const [answered, lost] = cards().map(card => card.text());

      expect(answered).toMatch(
        /^MSLigação recebida\s*Maria Souza\s*14:05\s*#12/
      );
      expect(answered).toContain('Atendida');
      expect(answered).toContain('1:15');
      expect(answered).toContain('WhatsApp Vendas');
      expect(answered).toContain('Atendente: Ana Lima');
      expect(answered).toContain('Ouvir');
      // The number of the contact is in the contact, not in the card.
      expect(answered).not.toContain('+5511900001111');
      expect(answered).not.toContain('2026');
      // Without a contact the number is the name, once.
      expect(lost.split('+5521900002222')).toHaveLength(2);
      expect(lost).toContain('Perdida');
      expect(lost).not.toContain('Atendente');
      expect(lost).not.toContain('Ouvir');
    });

    it('puts the calls in days instead of the date in each card', async () => {
      CallLogsAPI.get.mockResolvedValue(
        answer([
          call({ id: 'a', created_at: at('2026-12-18T14:05:00') }),
          call({ id: 'b', created_at: at('2026-12-18T08:00:00') }),
          call({ id: 'c', created_at: at('2026-12-17T20:10:00') }),
          call({ id: 'd', created_at: at('2026-12-02T10:00:00') }),
          call({ id: 'e', created_at: at('2025-11-30T10:00:00') }),
        ])
      );
      await visit('/calls');
      expect(daysShown()).toEqual([
        'Hoje',
        'Ontem',
        '2 de dez.',
        '30 de nov. de 2025',
      ]);
      expect(cards()).toHaveLength(5);
      expect(cards()[2].text()).toContain('20:10');
    });

    it('shows the day in each card when the order is not by time', async () => {
      CallLogsAPI.get.mockResolvedValue(
        answer([call({ created_at: at('2026-12-17T20:10:00') })])
      );
      await visit('/calls');
      expect(daysShown()).toEqual(['Ontem']);
      await byTestId('call-log-sort').get('select').setValue('-duration');
      await flushPromises();
      expect(lastRequest()).toMatchObject({ sort: '-duration' });
      expect(daysShown()).toEqual([]);
      expect(cards()[0].text()).toMatch(/17 de dez\.,? 20:10/);
    });

    it('opens the conversation from the card and the audio inside it', async () => {
      URL.createObjectURL = vi.fn(() => 'blob:call');
      URL.revokeObjectURL = vi.fn();
      vi.spyOn(WhatsappVoiceCallsAPI, 'recording').mockResolvedValue({
        data: new Blob(),
      });
      CallLogsAPI.get.mockResolvedValue(answer([call(), missed]));
      await visit('/calls');
      const push = vi.spyOn(router, 'push');

      await byTestId('call-log-open-recording').trigger('click');
      await flushPromises();
      expect(push).not.toHaveBeenCalled();
      expect(cards()[0].find('audio').exists()).toBe(true);

      await cards()[0].trigger('click');
      expect(push.mock.calls[0][0]).toMatchObject({
        name: 'inbox_conversation',
        params: { conversation_id: 42 },
      });
      // A phone call, even without a conversation, opens its own window.
      await cards()[1].trigger('click');
      expect(push.mock.calls[1][0]).toEqual({ query: { call: '1' } });
    });
  });

  it('hides recordings and transcripts from who cannot hear them', async () => {
    await visit('/calls', undefined, { denied: ['call_recording'] });

    expect(rows()[0]).toContain('Maria Souza');
    expect(rows()[0]).not.toContain('Ouvir');
    expect(
      wrapper.find('[data-testid="call-log-open-recording"]').exists()
    ).toBe(false);
  });

  it('opens the audio and the text below the call, one call at a time', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:call');
    URL.revokeObjectURL = vi.fn();
    const recording = vi
      .spyOn(WhatsappVoiceCallsAPI, 'recording')
      .mockResolvedValue({ data: new Blob() });
    vi.spyOn(WhatsappVoiceCallsAPI, 'transcript').mockResolvedValue({
      data: { segments: [{ start: 4, speaker: 'agent', text: 'Bom dia' }] },
    });
    CallLogsAPI.get.mockResolvedValue(
      answer([call({ transcript: 'ready' }), call({ id: 'w-2', call_id: 2 })])
    );
    await visit('/calls');
    const click = async id => {
      await byTestId(id).trigger('click');
      await flushPromises();
    };
    expect(recording).not.toHaveBeenCalled();

    await click('call-log-open-recording');
    expect(recording.mock.calls).toEqual([[1, 0]]);
    expect(wrapper.findAll('audio')).toHaveLength(1);

    // The first call now shows "Fechar", so this button is the second call's.
    await click('call-log-open-recording');
    expect(recording.mock.lastCall).toEqual([2, 0]);
    expect(wrapper.findAll('audio')).toHaveLength(1);

    await click('call-log-open-nothing');
    expect(wrapper.find('audio').exists()).toBe(false);

    await click('call-log-open-transcript');
    expect(wrapper.text()).toContain('Bom dia');
  });

  it('opens the conversation from the row, when there is one', async () => {
    CallLogsAPI.get.mockResolvedValue(
      answer([call(), call({ id: 'whatsapp-2', conversation_id: null })])
    );
    await visit('/calls');
    const push = vi.spyOn(router, 'push');
    const cells = wrapper.findAll('tbody tr').map(row => row.get('td'));
    await cells[1].trigger('click');
    expect(push).not.toHaveBeenCalled();
    await cells[0].trigger('click');
    expect(push.mock.calls[0][0]).toMatchObject({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
  });

  describe('a phone call (Twilio)', () => {
    // Fictitious call only.
    const details = (attributes = {}) => ({
      ...call({
        id: 'twilio-23',
        call_id: 23,
        display_id: 23,
        source: 'twilio',
        conversation_id: 55,
        inbox: { id: 9, name: 'Telefone' },
        transcript: 'unsupported',
      }),
      log: 'Ligação recebida · 1:15 · atendida por Ana Lima',
      ai: null,
      ...attributes,
    });
    const phone = details();
    // The window goes to the end of the page (<body>), over everything.
    const dialog = () => document.body.querySelector('dialog[open]');
    const panelText = () => dialog()?.textContent || '';
    const menus = () => wrapper.findAllComponents(RowMenu);

    beforeEach(() => {
      CallLogsAPI.get.mockResolvedValue(answer([call(), phone]));
      vi.spyOn(CallLogsAPI, 'twilioCall').mockResolvedValue({
        data: details(),
      });
    });

    it('opens in its own window on this page, never in a conversation', async () => {
      await visit('/calls?search=ana');
      const push = vi.spyOn(router, 'push');
      const cells = wrapper.findAll('tbody tr').map(row => row.get('td'));

      await cells[1].trigger('click');
      expect(push.mock.calls[0][0]).toEqual({
        query: { search: 'ana', call: '23' },
      });
      await flushPromises();
      expect(router.currentRoute.value.name).toBe('call_log');
      expect(CallLogsAPI.twilioCall).toHaveBeenCalledWith({ callId: '23' });
      expect(panelText()).toContain('Ligação recebida · 1:15');
      // The list stays as it was: the window does not load it again.
      expect(CallLogsAPI.get).toHaveBeenCalledTimes(1);
      // The name of the contact goes to the same window.
      expect(
        wrapper.findAll('tbody tr')[1].get('a').attributes('href')
      ).toContain('call=23');
    });

    it('has no "Abrir conversa" in its menu; WhatsApp keeps it', async () => {
      await visit('/calls');
      const [whatsapp, twilio] = menus().map(menu =>
        menu.props('items').map(({ key, label }) => [key, label])
      );
      expect(whatsapp).toContainEqual(['conversation', 'Abrir conversa']);
      expect(twilio).not.toContainEqual(
        expect.arrayContaining(['conversation'])
      );
      expect(twilio).toContainEqual(['details', 'Ver detalhes da ligação']);

      const push = vi.spyOn(router, 'push');
      menus()[1].vm.$emit('select', 'details');
      expect(push.mock.calls[0][0]).toEqual({ query: { call: '23' } });
    });

    it('opens from a link to the conversation of the call, at the message', async () => {
      await visit('/calls?conversation=55&messageId=9');
      expect(CallLogsAPI.twilioCall).toHaveBeenCalledWith({
        conversationId: '55',
        messageId: '9',
      });
      expect(panelText()).toContain('Ligação #23');
    });

    it('closes back to the list as it was', async () => {
      await visit('/calls?situation=missed&call=23');
      expect(panelText()).toContain('Ligação #23');

      [...dialog().querySelectorAll('button')]
        .find(button => button.textContent.trim() === 'Fechar')
        .click();
      await flushPromises();
      expect(router.currentRoute.value.query).toEqual({
        situation: 'missed',
      });
      expect(dialog()).toBeNull();
      expect(CallLogsAPI.get).toHaveBeenCalledTimes(1);
    });
  });

  it('asks the server for everything that is in the address', async () => {
    await visit(
      '/calls?search=maria&situation=missed&channel=inbox-3&direction=inbound&agent=5&recorded=1&period=custom&from=2026-12-01&to=2026-12-02&page=2'
    );
    const seconds = text => new Date(text).getTime() / 1000;
    expect(lastRequest()).toMatchObject({
      q: 'maria',
      situation: 'missed',
      inbox_id: '3',
      direction: 'inbound',
      agent_id: '5',
      recorded: true,
      since: seconds('2026-12-01T00:00:00'),
      until: seconds('2026-12-02T23:59:59'),
      page: 2,
      per_page: 25,
      sort: '-created_at',
    });
    expect(byTestId('call-log-filters-toggle').text()).toBe('Filtros (6)');
  });

  it('filters by period and channel, and goes back to the first page', async () => {
    await visit('/calls?page=2&search=maria');
    await choose('period', 'week');
    const firstDay = new Date('2026-12-12T00:00:00').getTime() / 1000;
    expect(lastRequest()).toMatchObject({ since: firstDay, page: 1 });
    expect(lastRequest()).not.toHaveProperty('until');

    await choose('channel', 'video');
    expect(lastRequest()).toMatchObject({ source: 'video', q: 'maria' });
    expect(router.currentRoute.value.query).toEqual({
      search: 'maria',
      period: 'week',
      channel: 'video',
    });

    await byTestId('call-log-filter-recorded').get('input').setValue(true);
    await flushPromises();
    expect(lastRequest()).toMatchObject({ recorded: true, source: 'video' });
  });

  it('opens on the missed calls nobody returned, as the Visão geral links', async () => {
    await visit('/calls?situation=unreturned&period=week');

    expect(lastRequest()).toMatchObject({
      situation: 'unreturned',
      since: new Date('2026-12-12T00:00:00').getTime() / 1000,
    });
    expect(wrapper.text()).toContain('Perdida sem retorno');
  });

  it('shows the numbers of the filter and clears everything at once', async () => {
    CallLogsAPI.get.mockResolvedValue(answer([], { avg_duration: null }));
    await visit('/calls?search=nada&situation=failed&direction=outbound');

    expect(byTestId('call-log-total-total').text()).toBe('Total0');
    expect(byTestId('call-log-total-average').text()).toBe('Duração média—');
    expect(wrapper.text()).toContain(
      'Nenhuma ligação encontrada com esta busca ou filtro.'
    );
    const clear = wrapper
      .findAll('button')
      .find(button => button.text().includes('Limpar'));
    await clear.trigger('click');
    await flushPromises();
    expect(router.currentRoute.value.query).toEqual({});
    expect(wrapper.get('input[type="search"]').element.value).toBe('');
    expect(lastRequest()).not.toHaveProperty('q');
    expect(lastRequest()).not.toHaveProperty('situation');
    expect(lastRequest()).not.toHaveProperty('direction');
    expect(wrapper.text()).toContain('Nenhuma ligação ainda.');
  });

  describe('Discador', () => {
    const voiceInbox = { id: 9, channel_type: 'Channel::TwilioVoice' };
    const phoneCall = (attributes = {}) =>
      call({
        id: 'twilio-9',
        source: 'twilio',
        inbox: { id: 9, name: 'Telefone' },
        ...attributes,
      });
    const menus = () => wrapper.findAllComponents(RowMenu);
    const keysOf = menu => menu.props('items').map(({ key }) => key);

    beforeEach(() => {
      resetTwilioVoiceCallState();
      vi.spyOn(TwilioVoiceCallsAPI, 'origins').mockResolvedValue({
        data: { available: true, payload: [{ id: 9, name: 'Telefone' }] },
      });
    });

    it('opens from the top, only for who can use it', async () => {
      await visit('/calls', ['agent'], { inboxes: [voiceInbox] });
      const button = byTestId('call-log-dialer');
      expect(button.attributes('aria-label')).toBe('Abrir o discador');
      await button.trigger('click');
      expect(dialerRequest.value).toEqual({
        inboxId: null,
        number: '',
      });

      wrapper.unmount();
      await visit('/calls', ['agent'], {
        inboxes: [voiceInbox],
        isDialerOn: false,
      });
      expect(wrapper.find('[data-testid="call-log-dialer"]').exists()).toBe(
        false
      );
      wrapper.unmount();
      await visit('/calls');
      expect(wrapper.find('[data-testid="call-log-dialer"]').exists()).toBe(
        false
      );
      expect(TwilioVoiceCallsAPI.origins).toHaveBeenCalledTimes(1);
    });

    it('offers to call back the phone calls of an inbox of the person', async () => {
      CallLogsAPI.get.mockResolvedValue(
        answer([
          phoneCall(),
          call(),
          video,
          phoneCall({ id: 'twilio-8', inbox: { id: 8, name: 'Outra' } }),
          phoneCall({ id: 'twilio-7', number: 'anonymous' }),
        ])
      );
      await visit('/calls', ['agent'], { inboxes: [voiceInbox] });
      expect(menus().map(menu => keysOf(menu).includes('call_back'))).toEqual([
        true,
        false,
        false,
        false,
        false,
      ]);
    });

    it('opens the Discador with the inbox and the number, on this page', async () => {
      CallLogsAPI.get.mockResolvedValue(answer([phoneCall()]));
      await visit('/calls', ['agent'], { inboxes: [voiceInbox] });
      const push = vi.spyOn(router, 'push');
      menus()[0].vm.$emit('select', 'call_back');
      expect(dialerRequest.value).toEqual({
        inboxId: 9,
        number: '+5511900001111',
      });
      expect(push).not.toHaveBeenCalled();
    });
  });

  it('offers the report only to who can open it', async () => {
    await visit('/calls');
    expect(wrapper.text()).toContain('Ver o relatório de ligações');
    wrapper.unmount();
    await visit('/calls', ['agent']);
    expect(wrapper.text()).not.toContain('Ver o relatório de ligações');
  });

  it('follows the calls that start and end while it is open', async () => {
    await visit('/calls');
    expect(CallLogsAPI.get).toHaveBeenCalledTimes(1);
    emitter.emit(WHATSAPP_VOICE_CALL_EVENTS.RINGING, {});
    emitter.emit(WHATSAPP_VOICE_CALL_EVENTS.UPDATED, {});
    await vi.advanceTimersByTimeAsync(1500);
    await flushPromises();
    expect(CallLogsAPI.get).toHaveBeenCalledTimes(2);
  });

  it('says when the list could not be loaded', async () => {
    CallLogsAPI.get.mockRejectedValue(new Error('offline'));
    await visit('/calls');
    expect(wrapper.text()).toContain('Não foi possível carregar as ligações.');
  });
});
