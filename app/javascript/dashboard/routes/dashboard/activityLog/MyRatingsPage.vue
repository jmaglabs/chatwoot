<script setup>
// Every rating of the signed-in person in the last 12 months, newest first:
// "Ver todas" of Minhas avaliações (Visão geral).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import RatingsList from './components/RatingsList.vue';
import { daysAgo, isoDay } from './filters';

// The most the API reads at once is 366 days.
const DAYS_BACK = 365;

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const userId = useMapGetter('getCurrentUserID');

const params = computed(() => ({
  since: daysAgo(DAYS_BACK),
  until: isoDay(new Date()),
  // An administrator sees everyone's by default; here, only their own.
  handled_by: 'human',
  handler_id: userId.value,
  score: 'rated',
  page: Math.max(1, Number(route.query.pagina) || 1),
}));

const setPage = pagina => router.replace({ query: { pagina } });
</script>

<template>
  <CrmPageLayout
    :title="t('ACTIVITY_LOG.MY_RATINGS.TITLE')"
    :description="t('ACTIVITY_LOG.MY_RATINGS.DESCRIPTION')"
    :back-url="accountScopedRoute('inbox_view')"
    :back-label="t('ACTIVITY_LOG.MY_RATINGS.BACK')"
  >
    <RatingsList
      :params="params"
      :empty-title="t('ACTIVITY_LOG.MY_RATINGS.EMPTY')"
      :empty-hint="t('ACTIVITY_LOG.MY_RATINGS.EMPTY_HINT')"
      @page="setPage"
    />
  </CrmPageLayout>
</template>
