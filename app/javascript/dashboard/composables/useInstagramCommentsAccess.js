import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const MODULES = {
  [INBOX_TYPES.INSTAGRAM]: FEATURE_FLAGS.CHANNEL_INSTAGRAM,
  [INBOX_TYPES.FB]: FEATURE_FLAGS.CHANNEL_FACEBOOK,
};

// Any of the modules opens the page; each one shows only its inboxes.
export const INSTAGRAM_COMMENTS_ACCESS = {
  featureFlag: Object.values(MODULES),
  permissions: [...ROLES, ATTENDANCE_PERMISSIONS],
};

// Who is offered "Comentários": only people with an inbox of Instagram or of a
// Facebook page that reads comments.
export function useInstagramCommentsAccess() {
  const inboxes = useMapGetter('inboxes/getInboxes');
  const { shouldShow } = usePolicy();

  const canOpenInstagramComments = computed(() =>
    inboxes.value.some(
      inbox =>
        inbox.reads_comments &&
        shouldShow(
          MODULES[inbox.channel_type],
          INSTAGRAM_COMMENTS_ACCESS.permissions
        )
    )
  );

  // The Pages whose Messenger welcome can be set up. The route of the inbox
  // settings decides who may open it.
  const facebookPages = computed(() =>
    inboxes.value.filter(
      inbox =>
        inbox.channel_type === INBOX_TYPES.FB &&
        shouldShow(MODULES[INBOX_TYPES.FB], [])
    )
  );

  return { canOpenInstagramComments, facebookPages };
}
