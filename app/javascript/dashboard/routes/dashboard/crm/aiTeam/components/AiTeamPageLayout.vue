<script setup>
import { useI18n } from 'vue-i18n';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiTeamTabs from './AiTeamTabs.vue';

// The frame of the three screens of the Equipe de IA (Central, Agentes and
// Registro de atividades): the same title, description and tabs on all of
// them, so changing tabs moves nothing. What each screen is about goes in
// intro, under the tabs. The scrollbar keeps its place too, so a short and a
// long screen have the same width.
defineProps({
  intro: { type: String, default: '' },
});

const { t } = useI18n();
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
