export const TWILIO_DIALER_ROUTE = 'twilio_dialer';

// Discador of the "Ligação (Twilio)" inboxes. Agents without a voice inbox see
// an empty state; the server only lets them call from their own inboxes.
export const routes = [
  {
    path: 'dialer',
    name: TWILIO_DIALER_ROUTE,
    meta: { permissions: ['administrator', 'agent'] },
    component: () => import('./TwilioDialerPage.vue'),
  },
];
