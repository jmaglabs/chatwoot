import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { CALL_MAKE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';

export const TWILIO_DIALER_ROUTE = 'twilio_dialer';

// Discador of the "Ligação (Twilio)" inboxes. Agents without a voice inbox see
// an empty state; the server only lets them call from their own inboxes.
// The page belongs to the account's Twilio resource (Super Admin > Recursos);
// with it off, existing inboxes still ring and call from the conversation.
export const routes = [
  {
    path: 'dialer',
    name: TWILIO_DIALER_ROUTE,
    meta: {
      featureFlag: FEATURE_FLAGS.CHANNEL_TWILIO,
      permissions: [...ROLES, CALL_MAKE_PERMISSIONS],
    },
    component: () => import('./TwilioDialerPage.vue'),
  },
];
