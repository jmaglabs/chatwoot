<script setup>
import { useI18n } from 'vue-i18n';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmAiCosts from '../../../settings/crmAi/Index.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';

// Agente de IA > Custos e uso: what the account AI spent and the optional
// monthly limit.
const { t } = useI18n();
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI.TITLE')"
    :description="t('CRM_AI.DESCRIPTION')"
  >
    <AiSetupWarning />
    <CrmAiCosts />
  </CrmPageLayout>
</template>
