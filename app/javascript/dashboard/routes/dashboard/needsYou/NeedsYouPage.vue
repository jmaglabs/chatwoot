<script setup>
// "Precisa de você": everything that already waits for a decision of the team,
// grouped by kind. Each group reads the list and calls the actions of its own
// screen, so the permissions are the same and nothing here spends AI.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import {
  ATTENDANCE_PERMISSIONS,
  REPORTS_PERMISSIONS,
} from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import AiTeamActivityList from '../activityLog/components/AiTeamActivityList.vue';
import CrmKnowledgeSuggestions from '../crm/aiAgents/components/CrmKnowledgeSuggestions.vue';
import { ACTIVITY_LOG_ROUTES } from '../activityLog/activityLog.routes';
import { ATTENDANCE_ROUTE } from '../crm/attendance/attendance.routes';
import { GOOGLE_REVIEWS_ROUTE } from '../googleBusiness/googleBusiness.routes';
import { INSTAGRAM_COMMENTS_ROUTE } from '../instagramComments/instagramComments.routes';
import ActionApprovals from './components/ActionApprovals.vue';
import HelpRequests from './components/HelpRequests.vue';
import NeedsYouSection from './components/NeedsYouSection.vue';
import PendingComments from './components/PendingComments.vue';
import PendingReviews from './components/PendingReviews.vue';

// Who opens the Equipe de IA tab of Registro de atividades.
const AI_TEAM_PERMISSIONS = [
  'administrator',
  REPORTS_PERMISSIONS,
  'contact_edit',
  ATTENDANCE_PERMISSIONS,
];

const { t } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { can, shouldShow } = usePolicy();
const { commentInboxes } = useSocialAccess();
const hasGoogleReviews = useMapGetter('googleBusinessReviews/isAvailable');

const access = computed(() => {
  const hasAi = shouldShow(FEATURE_FLAGS.AI_AGENTS, []);
  const managesAgents = hasAi && can('ai_agent_manage');
  const attends = can(ATTENDANCE_PERMISSIONS);
  return {
    approvals: managesAgents,
    help: attends,
    team: shouldShow(FEATURE_FLAGS.AI_AGENTS, AI_TEAM_PERMISSIONS),
    comments: attends && commentInboxes.value.length > 0,
    reviews: attends && Boolean(hasGoogleReviews.value),
    knowledge: managesAgents,
  };
});

// What each group read: { count, more } or { failed }.
const groups = ref({});
// Reading again mounts every group anew.
const round = ref(0);
const report = (key, state) => {
  groups.value = { ...groups.value, [key]: state };
};
const handlersOf = key => ({
  count: (count, more) => report(key, { count, more }),
  failed: () => report(key, { failed: true }),
});
const handlers = Object.fromEntries(
  ['approvals', 'help', 'team', 'comments', 'reviews', 'knowledge'].map(key => [
    key,
    handlersOf(key),
  ])
);
const readAgain = () => {
  groups.value = {};
  round.value += 1;
};
watch(accountId, readAgain);

const isShown = key =>
  Boolean(groups.value[key]?.failed || groups.value[key]?.count);
const open = computed(() =>
  Object.keys(access.value).filter(key => access.value[key])
);
const isLoading = computed(() => open.value.some(key => !groups.value[key]));
const isClear = computed(() => !isLoading.value && !open.value.some(isShown));
</script>

<template>
  <CrmPageLayout
    :title="t('NEEDS_YOU.TITLE')"
    :description="t('NEEDS_YOU.DESCRIPTION')"
  >
    <template #actions>
      <Button
        size="sm"
        variant="faded"
        color="slate"
        icon="i-lucide-refresh-cw"
        :label="t('NEEDS_YOU.REFRESH')"
        data-testid="needs-you-refresh"
        @click="readAgain"
      />
    </template>

    <div :key="round" class="flex flex-col min-w-0 gap-6">
      <NeedsYouSection
        v-if="access.approvals"
        v-show="isShown('approvals')"
        :title="t('NEEDS_YOU.GROUPS.APPROVALS')"
        :state="groups.approvals"
        data-testid="needs-you-approvals"
      >
        <ActionApprovals
          @count="handlers.approvals.count"
          @failed="handlers.approvals.failed"
        />
      </NeedsYouSection>

      <NeedsYouSection
        v-if="access.help"
        v-show="isShown('help')"
        :title="t('NEEDS_YOU.GROUPS.HELP')"
        :state="groups.help"
        :to="accountScopedRoute(ATTENDANCE_ROUTE, {}, { tab: 'guidance' })"
        data-testid="needs-you-help"
      >
        <HelpRequests
          @count="handlers.help.count"
          @failed="handlers.help.failed"
        />
      </NeedsYouSection>

      <NeedsYouSection
        v-if="access.team"
        v-show="isShown('team')"
        :title="t('NEEDS_YOU.GROUPS.TEAM')"
        :state="groups.team"
        :to="accountScopedRoute(ACTIVITY_LOG_ROUTES.AI_TEAM)"
        data-testid="needs-you-team"
      >
        <AiTeamActivityList
          status="proposed"
          @count="handlers.team.count"
          @failed="handlers.team.failed"
        />
      </NeedsYouSection>

      <NeedsYouSection
        v-if="access.comments"
        v-show="isShown('comments')"
        :title="t('NEEDS_YOU.GROUPS.COMMENTS')"
        :state="groups.comments"
        :to="accountScopedRoute(INSTAGRAM_COMMENTS_ROUTE)"
        data-testid="needs-you-comments"
      >
        <PendingComments
          @count="handlers.comments.count"
          @failed="handlers.comments.failed"
        />
      </NeedsYouSection>

      <NeedsYouSection
        v-if="access.reviews"
        v-show="isShown('reviews')"
        :title="t('NEEDS_YOU.GROUPS.REVIEWS')"
        :state="groups.reviews"
        :to="
          accountScopedRoute(GOOGLE_REVIEWS_ROUTE, {}, { status: 'awaiting' })
        "
        data-testid="needs-you-reviews"
      >
        <PendingReviews
          @count="handlers.reviews.count"
          @failed="handlers.reviews.failed"
        />
      </NeedsYouSection>

      <NeedsYouSection
        v-if="access.knowledge"
        v-show="isShown('knowledge')"
        :title="t('NEEDS_YOU.GROUPS.KNOWLEDGE')"
        :state="groups.knowledge"
        data-testid="needs-you-knowledge"
      >
        <CrmKnowledgeSuggestions
          @count="handlers.knowledge.count"
          @failed="handlers.knowledge.failed"
        />
      </NeedsYouSection>
    </div>

    <div v-if="isLoading" class="flex justify-center py-6">
      <Spinner />
    </div>
    <p
      v-else-if="isClear"
      class="py-10 m-0 text-sm text-center text-n-slate-11"
      data-testid="needs-you-clear"
    >
      {{ t('NEEDS_YOU.CLEAR') }}
    </p>
  </CrmPageLayout>
</template>
