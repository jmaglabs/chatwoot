<script setup>
import { useI18n } from 'vue-i18n';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmCompanyMemory from '../components/CrmCompanyMemory.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';

// Agente de IA > Memória da empresa: the short facts every agent knows.
const { t } = useI18n();
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_COMPANY_MEMORY.PAGE_TITLE')"
    :description="t('CRM_COMPANY_MEMORY.INTRO')"
  >
    <AiSetupWarning />
    <CrmCompanyMemory />
  </CrmPageLayout>
</template>
