import {
  openTwilioDialer,
  TWILIO_DIALER_ACCESS,
} from 'dashboard/composables/useTwilioDialer';
import { CALL_LOG_ROUTE } from '../callLog/callLog.routes';

export const TWILIO_DIALER_ROUTE = 'twilio_dialer';

// The Discador was a page. Its address still works for who saved it: it goes to
// Ligações with the window open. The meta says who sees the Discador in the
// menu and in "Ver tudo em Atendimento".
export const routes = [
  {
    path: 'dialer',
    name: TWILIO_DIALER_ROUTE,
    meta: TWILIO_DIALER_ACCESS,
    redirect: ({ params }) => {
      openTwilioDialer();
      return { name: CALL_LOG_ROUTE, params };
    },
  },
];
