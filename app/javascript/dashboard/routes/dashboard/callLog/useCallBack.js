import { useTwilioDialer } from 'dashboard/composables/useTwilioDialer';
import { useTwilioVoiceOrigins } from 'dashboard/composables/useTwilioVoiceCall';

// "Ligar de volta": phone calls only, from the inbox of the call. The Discador
// opens with both filled in; the person decides to dial.
export function useCallBack() {
  const { canOpenDialer, openDialer } = useTwilioDialer();
  const { origins } = useTwilioVoiceOrigins();

  const canCallBack = ({ source, number, inbox }) =>
    source === 'twilio' &&
    canOpenDialer.value &&
    /^\+?\d{8,}$/.test(number || '') &&
    origins.value.some(({ id }) => id === inbox?.id);

  const callBack = ({ inbox, number }) =>
    openDialer({ inboxId: inbox.id, number });

  return { canCallBack, callBack };
}
