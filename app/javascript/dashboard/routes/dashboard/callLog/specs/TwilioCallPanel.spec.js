import { flushPromises, mount } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import CallLogsAPI from 'dashboard/api/callLogs';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { dialerRequest } from 'dashboard/composables/useTwilioDialer';
import { usePolicy } from 'dashboard/composables/usePolicy';
import {
  resetTwilioVoiceCallState,
  useTwilioVoiceOrigins,
} from 'dashboard/composables/useTwilioVoiceCall';
import CallCaptures from 'dashboard/components-next/message/bubbles/CallCaptures.vue';
import TwilioCallPanel from '../components/TwilioCallPanel.vue';

withFullI18n('pt_BR');
vi.mock('dashboard/composables/usePolicy');
// jsdom has no dialog methods.
HTMLDialogElement.prototype.showModal = function showModal() {
  this.setAttribute('open', '');
};
HTMLDialogElement.prototype.close = function close() {
  this.removeAttribute('open');
  this.dispatchEvent(new Event('close'));
};

// Fictitious people, numbers and words only.
const phoneCall = (attributes = {}) => ({
  id: 'twilio-23',
  call_id: 23,
  display_id: 23,
  source: 'twilio',
  direction: 'inbound',
  situation: 'answered',
  contact: { id: 7, name: 'Maria Souza', phone_number: '+5511900001111' },
  number: '+5511900001111',
  conversation_id: 55,
  inbox: { id: 9, name: 'Telefone', channel_type: 'Channel::TwilioVoice' },
  agent: null,
  created_at: 1766000000,
  duration_seconds: 135,
  recording: 'ready',
  recording_parts: 1,
  transcript: 'unsupported',
  log: 'Ligação recebida · 2:15 · atendida pela IA Bia',
  ai: {
    agent_name: 'Bia',
    outcome: 'resolved',
    summary: 'Quer saber o horário da loja.',
    message_taken: false,
  },
  ai_transcript: 'Cliente: Bom dia\n\nBia: Bom dia, como posso ajudar?',
  ...attributes,
});

describe('TwilioCallPanel', () => {
  let wrapper;

  const dialog = () => document.body.querySelector('dialog[open]');
  const text = () => dialog()?.textContent || '';
  const byTestId = id => dialog()?.querySelector(`[data-testid="${id}"]`);
  const buttonNamed = name =>
    [...dialog().querySelectorAll('button')].find(
      button => button.textContent.trim() === name
    );

  const show = async (
    request = { callId: '23' },
    { denied = [], canDial = true } = {}
  ) => {
    usePolicy.mockReturnValue({
      checkPermissions: () => true,
      shouldShow: () => canDial,
      can: permission => !denied.includes(permission),
    });
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/accounts/:accountId/calls',
          name: 'call_log',
          component: { template: '<div />' },
        },
        {
          path: '/accounts/:accountId/contacts/:contactId',
          name: 'contacts_edit',
          component: { template: '<div />' },
        },
      ],
    });
    await router.push('/accounts/1/calls');
    // The page ("Ligações") loads the inboxes this person calls from.
    await useTwilioVoiceOrigins().loadOrigins();
    wrapper = mount(TwilioCallPanel, {
      props: { request },
      global: {
        plugins: [
          router,
          createStore({
            getters: {
              getCurrentAccountId: () => 1,
              getCurrentRole: () => 'administrator',
              'inboxes/getInboxes': () => [
                { id: 9, channel_type: 'Channel::TwilioVoice' },
              ],
            },
          }),
        ],
      },
    });
    await flushPromises();
  };

  beforeEach(() => {
    resetTwilioVoiceCallState();
    dialerRequest.value = null;
    vi.spyOn(CallLogsAPI, 'twilioCall').mockResolvedValue({
      data: phoneCall(),
    });
    vi.spyOn(TwilioVoiceCallsAPI, 'origins').mockResolvedValue({
      data: { available: true, payload: [{ id: 9, name: 'Telefone' }] },
    });
  });
  afterEach(() => {
    wrapper?.unmount();
    vi.restoreAllMocks();
  });

  it('shows the call alone: who, how it went, what the AI did, no reply box', async () => {
    await show();

    expect(CallLogsAPI.twilioCall).toHaveBeenCalledWith({ callId: '23' });
    expect(text()).toContain('Ligação #23');
    expect(byTestId('twilio-call-panel-name').textContent).toContain(
      'Maria Souza'
    );
    expect(text()).toContain('+5511900001111');
    expect(text()).toContain('Ligação recebida · Telefone');
    expect(text()).toContain('Atendida');
    expect(text()).toContain('2:15');
    expect(byTestId('twilio-call-panel-log').textContent).toContain(
      'atendida pela IA Bia'
    );
    const ai = byTestId('twilio-call-panel-ai');
    expect(ai.textContent).toContain('Atendida pela IA Bia');
    expect(ai.textContent).toContain('Resumo');
    expect(ai.textContent).toContain('Quer saber o horário da loja.');
    expect(byTestId('twilio-call-panel-transcript').textContent).toContain(
      'Bia: Bom dia, como posso ajudar?'
    );
    expect(wrapper.findComponent(CallCaptures).props()).toMatchObject({
      callId: 23,
      number: 23,
      source: 'twilio',
      recording: 'ready',
    });
    expect(byTestId('twilio-call-panel-contact').getAttribute('href')).toBe(
      '/accounts/1/contacts/7'
    );
    // Nothing to answer here, and no way to the conversation.
    expect(dialog().querySelector('textarea, [contenteditable]')).toBeNull();
    expect(text()).not.toContain('Abrir conversa');
  });

  it('calls a message of the caller "Recado"', async () => {
    CallLogsAPI.twilioCall.mockResolvedValue({
      data: phoneCall({
        ai: {
          agent_name: 'Bia',
          summary: 'Ligar amanhã.',
          message_taken: true,
        },
      }),
    });
    await show({ conversationId: '55', messageId: '9' });

    expect(CallLogsAPI.twilioCall).toHaveBeenCalledWith({
      conversationId: '55',
      messageId: '9',
    });
    expect(byTestId('twilio-call-panel-ai').textContent).toContain('Recado');
  });

  it('shows no AI part for a call the AI did not take', async () => {
    CallLogsAPI.twilioCall.mockResolvedValue({
      data: phoneCall({ ai: null, ai_transcript: null }),
    });
    await show();
    expect(byTestId('twilio-call-panel-ai')).toBeNull();
  });

  it('shows the key the caller chose in the call menu, only when there was one', async () => {
    await show();
    expect(byTestId('twilio-call-panel-menu-choice')).toBeNull();
    wrapper.unmount();

    CallLogsAPI.twilioCall.mockResolvedValue({
      data: phoneCall({ menu_choice: '2 · Suporte' }),
    });
    await show();
    expect(byTestId('twilio-call-panel-menu-choice').textContent.trim()).toBe(
      'Escolheu 2 · Suporte'
    );
  });

  it('hides the recording from who cannot hear it', async () => {
    await show(undefined, { denied: ['call_recording'] });
    expect(wrapper.findComponent(CallCaptures).exists()).toBe(false);
  });

  it('calls back from the inbox of the call and closes', async () => {
    await show();
    byTestId('twilio-call-panel-call-back').click();
    await flushPromises();

    expect(dialerRequest.value).toEqual({
      inboxId: 9,
      number: '+5511900001111',
    });
    expect(wrapper.emitted('close')).toHaveLength(1);
    expect(dialog()).toBeNull();
  });

  it('offers no call back to who cannot dial', async () => {
    await show(undefined, { canDial: false });
    expect(byTestId('twilio-call-panel-call-back')).toBeNull();
  });

  it('says when the call is not one the person can see', async () => {
    CallLogsAPI.twilioCall.mockRejectedValue({ response: { status: 404 } });
    await show();
    expect(text()).toContain(
      'Esta ligação não está entre as que você pode ver.'
    );
    expect(byTestId('twilio-call-panel-retry')).toBeNull();
  });

  it('tries again when the call could not be loaded', async () => {
    CallLogsAPI.twilioCall.mockRejectedValueOnce({
      response: { status: 500 },
    });
    await show();
    expect(text()).toContain('Não foi possível carregar a ligação.');

    byTestId('twilio-call-panel-retry').click();
    await flushPromises();
    expect(CallLogsAPI.twilioCall).toHaveBeenCalledTimes(2);
    expect(text()).toContain('Quer saber o horário da loja.');
  });

  it('closes when the address no longer has a call, and tells the page', async () => {
    await show();
    await wrapper.setProps({ request: null });
    await flushPromises();
    expect(dialog()).toBeNull();

    await wrapper.setProps({ request: { callId: '24' } });
    await flushPromises();
    expect(CallLogsAPI.twilioCall).toHaveBeenLastCalledWith({ callId: '24' });
    buttonNamed('Fechar').click();
    await flushPromises();
    expect(wrapper.emitted('close').length).toBeGreaterThan(0);
    expect(dialog()).toBeNull();
  });
});
