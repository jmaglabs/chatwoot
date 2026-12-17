<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import CrmAiProvider from './Provider.vue';
import OpenRouterKey from './OpenRouterKey.vue';
import { ROUTES, TABS } from '../../crm/aiAgents/helpers';

// Settings > Inteligência artificial (account admins only). Each account
// brings its own keys; the optional monthly limit and the costs stay on the AI
// agents page.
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
        <OpenRouterKey />
        <p
          class="text-body-main text-n-slate-11 mb-0 pb-10 break-words"
          data-testid="ai-settings-costs"
        >
          {{ t('CRM_AI.SETTINGS_PAGE.COSTS') }}
          <router-link
            :to="accountScopedRoute(ROUTES.INDEX, {}, { tab: TABS.COSTS })"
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
