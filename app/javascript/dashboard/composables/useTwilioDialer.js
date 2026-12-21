import { computed, shallowRef } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { CALL_MAKE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

// The Discador is one window over the current screen (TwilioDialerDialog, in
// App.vue), opened from the menu, from "Ver tudo em Atendimento" and from
// Ligações. It belongs to the account's Twilio resource (Super Admin >
// Recursos); with it off, existing inboxes still ring and call from the
// conversation.
export const TWILIO_DIALER_ACCESS = {
  featureFlag: FEATURE_FLAGS.CHANNEL_TWILIO,
  permissions: [...ROLES, CALL_MAKE_PERMISSIONS],
};

// What was asked to open, until the window takes it.
export const dialerRequest = shallowRef(null);

// `inboxId` and `number` come filled in ("Ligar de volta"); nothing is dialed.
export const openTwilioDialer = ({ inboxId = null, number = '' } = {}) => {
  dialerRequest.value = { inboxId, number };
};

export function useTwilioDialer() {
  const inboxes = useMapGetter('inboxes/getInboxes');
  const { shouldShow } = usePolicy();

  const isDialerOn = computed(() =>
    shouldShow(
      TWILIO_DIALER_ACCESS.featureFlag,
      TWILIO_DIALER_ACCESS.permissions
    )
  );
  // Who is offered the Discador: only people with a "Ligação (Twilio)" inbox.
  const canOpenDialer = computed(
    () =>
      isDialerOn.value &&
      inboxes.value.some(
        inbox => inbox.channel_type === INBOX_TYPES.TWILIO_VOICE
      )
  );

  return { isDialerOn, canOpenDialer, openDialer: openTwilioDialer };
}
