import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import {
  ATTENDANCE_PERMISSIONS,
  REPORTS_PERMISSIONS,
} from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Who opens the Equipe de IA tab of Registro de atividades.
const AI_TEAM_PERMISSIONS = [
  'administrator',
  REPORTS_PERMISSIONS,
  'contact_edit',
  ATTENDANCE_PERMISSIONS,
];

// Which groups of "Para decidir" the person has: each one asks for the same
// permission as its own screen.
export function useDecideAccess() {
  const { can, shouldShow } = usePolicy();
  const { commentInboxes } = useSocialAccess();
  const hasGoogleReviews = useMapGetter('googleBusinessReviews/isAvailable');

  return computed(() => {
    const hasAi = shouldShow(FEATURE_FLAGS.AI_AGENTS, []);
    const managesAgents = hasAi && can('ai_agent_manage');
    const attends = can(ATTENDANCE_PERMISSIONS);
    return {
      approvals: managesAgents,
      team: shouldShow(FEATURE_FLAGS.AI_AGENTS, AI_TEAM_PERMISSIONS),
      comments: attends && commentInboxes.value.length > 0,
      reviews: attends && Boolean(hasGoogleReviews.value),
      knowledge: managesAgents,
    };
  });
}
