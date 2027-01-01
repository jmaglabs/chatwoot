import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import {
  ATTENDANCE_PERMISSIONS,
  ROLES,
  SOCIAL_PERMISSIONS,
} from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const MODULES = {
  [INBOX_TYPES.INSTAGRAM]: FEATURE_FLAGS.CHANNEL_INSTAGRAM,
  [INBOX_TYPES.FB]: FEATURE_FLAGS.CHANNEL_FACEBOOK,
};

// Any of the modules opens the pages; each one shows only its inboxes.
export const INSTAGRAM_COMMENTS_ACCESS = {
  featureFlag: Object.values(MODULES),
  permissions: [...ROLES, ATTENDANCE_PERMISSIONS],
};

// "Publicações" and "Biblioteca".
export const SOCIAL_ACCESS = {
  featureFlag: Object.values(MODULES),
  permissions: ['administrator', SOCIAL_PERMISSIONS],
};

// "Redes sociais" is offered only to people with an inbox of Instagram or of a
// Facebook page that reads posts and comments; each page then asks for its own
// permission. The chats of both networks stay in Conversations.
export function useSocialAccess() {
  const inboxes = useMapGetter('inboxes/getInboxes');
  const { shouldShow } = usePolicy();

  const commentInboxes = computed(() =>
    inboxes.value.filter(
      inbox =>
        inbox.reads_comments && shouldShow(MODULES[inbox.channel_type], [])
    )
  );
  const hasSocialInbox = computed(() => commentInboxes.value.length > 0);

  return { commentInboxes, hasSocialInbox };
}
