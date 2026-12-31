<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useRouteAccess } from 'dashboard/components-next/sidebar/provider';
import { ACTIVITY_LOG_ROUTES } from '../../../activityLog/activityLog.routes';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiTeamTabs from './AiTeamTabs.vue';

// The frame of the two screens of the Equipe de IA (Central and Agentes): the
// same title, description and tabs on both, so changing tabs moves nothing.
// What each screen is about goes in intro, under the tabs. The scrollbar keeps
// its place too, so a short and a long screen have the same width. What the
// team did is in Registro de atividades: the link under the tabs goes there.
defineProps({
  intro: { type: String, default: '' },
});

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { isAllowed } = useRouteAccess();

const logRoute = computed(() => {
  const route = accountScopedRoute(ACTIVITY_LOG_ROUTES.AI_TEAM);
  return isAllowed(route) ? route : null;
});
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_TEAM.HEADER.TITLE')"
    :description="t('CRM_AI_TEAM.HEADER.DESCRIPTION')"
    stable-scrollbar
  >
    <template #tabs>
      <AiTeamTabs />
    </template>
    <RouterLink
      v-if="logRoute"
      :to="logRoute"
      class="self-start text-sm font-medium break-words text-n-blue-11 hover:underline"
      data-testid="ai-team-log-link"
    >
      {{ t('CRM_AI_TEAM.LOG_LINK') }}
    </RouterLink>
    <p
      v-if="intro"
      class="m-0 text-sm break-words text-n-slate-11"
      data-testid="ai-team-intro"
    >
      {{ intro }}
    </p>
    <slot />
  </CrmPageLayout>
</template>
