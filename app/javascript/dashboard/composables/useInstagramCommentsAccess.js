import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

export const INSTAGRAM_COMMENTS_ACCESS = {
  featureFlag: FEATURE_FLAGS.CHANNEL_INSTAGRAM,
  permissions: [...ROLES, ATTENDANCE_PERMISSIONS],
};

// Who is offered "Comentários do Instagram": only people with an Instagram
// inbox whose login may read comments.
export function useInstagramCommentsAccess() {
  const inboxes = useMapGetter('inboxes/getInboxes');
  const { shouldShow } = usePolicy();

  const canOpenInstagramComments = computed(
    () =>
      shouldShow(
        INSTAGRAM_COMMENTS_ACCESS.featureFlag,
        INSTAGRAM_COMMENTS_ACCESS.permissions
      ) &&
      inboxes.value.some(
        inbox =>
          inbox.channel_type === INBOX_TYPES.INSTAGRAM && inbox.reads_comments
      )
  );

  return { canOpenInstagramComments };
}
