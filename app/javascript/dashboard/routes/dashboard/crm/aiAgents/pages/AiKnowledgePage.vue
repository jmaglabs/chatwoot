<script setup>
import { useI18n } from 'vue-i18n';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';

// Agente de IA > Base de conhecimento: the articles every agent reads.
const { t } = useI18n();
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_KNOWLEDGE.PAGE_TITLE')"
    :description="t('CRM_KNOWLEDGE.INTRO')"
  >
    <AiSetupWarning />
    <CrmKnowledgeBase />
  </CrmPageLayout>
</template>
