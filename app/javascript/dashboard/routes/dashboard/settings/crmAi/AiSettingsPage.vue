<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import CrmAiProvider from './Provider.vue';
import AiSettingsTabs from './AiSettingsTabs.vue';
import { aiSettingsTab } from './helpers';
import { ROUTES } from '../../crm/aiAgents/helpers';
import { ROUTES as AI_TEAM_ROUTES } from '../../crm/aiTeam/helpers';

// Configurações da IA (account admins only; in Settings and in the Agente de IA
// menu), in tabs (?tab=): Geral (the main AI, its reserves and which providers
// have a key), Agentes de IA (what new agents start with, language and tone),
// Equipe de IA (which AI it follows: the one of Geral), Pesquisa na web and Voz. Each
// account brings its own keys, kept in Integrações: these tabs only show
// whether each one is saved. What has its own page is only linked: the keys
// (Integrações), the agents themselves, the Equipe de IA agents, the AI of the
// calls (each inbox) and the limit and costs (Custos e uso).
const { t } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();

const activeTab = computed(() => aiSettingsTab(route.query));

// Where the rest of each subject lives.
const POINTERS = {
  agents: { key: 'AGENTS', name: ROUTES.INDEX },
  team: { key: 'TEAM', name: AI_TEAM_ROUTES.SETTINGS },
  voice: { key: 'VOICE', name: 'settings_inbox_list' },
};
const pointer = computed(() => POINTERS[activeTab.value]);
</script>

<template>
  <SettingsLayout>
    <template #header>
      <div class="flex flex-col w-full">
        <BaseSettingsHeader
          :title="t('CRM_AI.SETTINGS_PAGE.TITLE')"
          :description="t('CRM_AI.SETTINGS_PAGE.DESCRIPTION')"
        />
        <AiSettingsTabs :active="activeTab" />
      </div>
    </template>
    <template #body>
      <div
        class="flex flex-col gap-6 max-w-3xl min-w-0"
        data-testid="ai-settings-page"
        :data-tab="activeTab"
      >
        <CrmAiProvider :tab="activeTab" />
        <p
          v-if="pointer"
          class="px-4 py-3 mb-0 rounded-xl text-body-main text-n-slate-12 bg-n-alpha-1 dark:bg-n-solid-1 break-words"
          :data-testid="`ai-settings-pointer-${activeTab}`"
        >
          {{ t(`CRM_AI.SETTINGS_PAGE.POINTERS.${pointer.key}`) }}
          <router-link
            :to="accountScopedRoute(pointer.name)"
            class="font-medium underline"
            data-testid="ai-settings-pointer-link"
          >
            {{ t(`CRM_AI.SETTINGS_PAGE.POINTERS.${pointer.key}_LINK`) }}
          </router-link>
        </p>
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
