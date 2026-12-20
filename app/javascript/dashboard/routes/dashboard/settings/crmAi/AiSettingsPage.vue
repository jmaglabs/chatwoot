<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import CrmAiProvider from './Provider.vue';
import { ROUTES } from '../../crm/aiAgents/helpers';

// Configurações da IA (account admins only; in Settings and in the Agente de IA
// menu). Each account brings its own key of each provider and of each web search
// service; it also holds the defaults of the agents. The optional monthly limit and
// the costs stay in Agente de IA > Custos e uso.
const { t } = useI18n();
const { accountScopedRoute } = useAccount();
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('CRM_AI.SETTINGS_PAGE.TITLE')"
        :description="t('CRM_AI.SETTINGS_PAGE.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-6 max-w-3xl" data-testid="ai-settings-page">
        <CrmAiProvider />
        <p
          class="text-body-main text-n-slate-11 mb-0 pb-10 break-words"
          data-testid="ai-settings-costs"
        >
          {{ t('CRM_AI.SETTINGS_PAGE.COSTS') }}
          <router-link
            :to="accountScopedRoute(ROUTES.USAGE)"
            class="font-medium underline"
            data-testid="ai-settings-costs-link"
          >
            {{ t('CRM_AI.SETTINGS_PAGE.COSTS_LINK') }}
          </router-link>
        </p>
      </div>
    </template>
  </SettingsLayout>
</template>
