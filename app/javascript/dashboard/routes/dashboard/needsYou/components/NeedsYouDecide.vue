<script setup>
// The tab "Para decidir" of "Precisa de você": what waits for a decision of the
// team, grouped by kind. Each group reads the list and calls the actions of its
// own screen, so the permissions are the same and nothing here spends AI. The
// conversations asking for help are not here: they are the tab "Aguardando
// orientação".
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';

import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiTeamActivityList from '../../activityLog/components/AiTeamActivityList.vue';
import CrmKnowledgeSuggestions from '../../crm/aiAgents/components/CrmKnowledgeSuggestions.vue';
import { ACTIVITY_LOG_ROUTES } from '../../activityLog/activityLog.routes';
import { GOOGLE_REVIEWS_ROUTE } from '../../googleBusiness/googleBusiness.routes';
import { INSTAGRAM_COMMENTS_ROUTE } from '../../instagramComments/instagramComments.routes';
import { useDecideAccess } from '../composables/useDecideAccess';
import ActionApprovals from './ActionApprovals.vue';
import NeedsYouSection from './NeedsYouSection.vue';
import PendingComments from './PendingComments.vue';
import PendingReviews from './PendingReviews.vue';

const props = defineProps({
  // The page shows an alert above: the tab is not empty.
  hasAlerts: { type: Boolean, default: false },
});

const { t } = useI18n();
const store = useStore();
const { accountId, accountScopedRoute } = useAccount();
const access = useDecideAccess();

// What each group read: { count, more } or { failed }.
const groups = ref({});
// Another account mounts every group anew.
const round = ref(0);
const report = (key, state) => {
  const before = groups.value[key]?.count;
  groups.value = { ...groups.value, [key]: state };
  // Something was decided here: the numbers of the menu and of the tab too.
  if (before !== undefined && before !== state.count) {
    store.dispatch('crmAlerts/fetchSummary');
  }
};
const handlersOf = key => ({
  count: (count, more) => report(key, { count, more }),
  failed: () => report(key, { failed: true }),
});
const handlers = Object.fromEntries(
  ['approvals', 'team', 'comments', 'reviews', 'knowledge'].map(key => [
    key,
    handlersOf(key),
  ])
);
watch(accountId, () => {
  groups.value = {};
  round.value += 1;
});

const isShown = key =>
  Boolean(groups.value[key]?.failed || groups.value[key]?.count);
const open = computed(() =>
  Object.keys(access.value).filter(key => access.value[key])
);
const isLoading = computed(() => open.value.some(key => !groups.value[key]));
const isClear = computed(
  () => !isLoading.value && !props.hasAlerts && !open.value.some(isShown)
);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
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
  </div>
</template>
