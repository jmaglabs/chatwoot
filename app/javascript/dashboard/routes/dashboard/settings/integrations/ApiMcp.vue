<script setup>
// Settings > Integrations > API e MCP: the accesses an administrator gives to
// Claude, Codex or another AI to configure the AI agents (they need the AI
// agents module), plus where to find the API token and the API reference.
// Bots that answer customers by API or MCP stay in Settings > Bots.
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import AiMcpAccess from '../../crm/aiAgents/components/AiMcpAccess.vue';

const { t } = useI18n();
const { accountScopedRoute, isModuleOn } = useAccount();
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('INTEGRATION_SETTINGS.API_MCP.NAME')"
        :description="t('INTEGRATION_SETTINGS.API_MCP.HEADER_DESCRIPTION')"
        :back-button-label="t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div class="flex flex-col min-w-0 gap-4 pb-8">
        <AiMcpAccess v-if="isModuleOn(FEATURE_FLAGS.AI_AGENTS)" class="!mt-0" />
        <p
          v-else
          data-testid="api-mcp-module-off"
          class="px-4 py-3 mb-0 text-sm break-words border rounded-xl border-n-weak text-n-slate-11"
        >
          {{ t('INTEGRATION_SETTINGS.API_MCP.MODULE_OFF') }}
        </p>

        <section
          data-testid="api-mcp-api"
          class="flex flex-col min-w-0 gap-2 px-4 py-4 border rounded-xl border-n-weak"
        >
          <h3 class="mb-0 text-base font-medium break-words text-n-slate-12">
            {{ t('INTEGRATION_SETTINGS.API_MCP.API.TITLE') }}
          </h3>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('INTEGRATION_SETTINGS.API_MCP.API.DESCRIPTION') }}
          </p>
          <div class="flex flex-wrap gap-x-4 gap-y-2">
            <RouterLink
              data-testid="api-mcp-token"
              :to="accountScopedRoute('profile_settings_index')"
              class="inline-flex items-center gap-1 text-sm font-medium text-n-blue-11 hover:underline"
            >
              <span class="i-lucide-key-round size-3.5 shrink-0" />
              {{ t('INTEGRATION_SETTINGS.API_MCP.API.TOKEN_LINK') }}
            </RouterLink>
            <a
              data-testid="api-mcp-reference"
              href="/api-reference"
              target="_blank"
              rel="noopener"
              class="inline-flex items-center gap-1 text-sm font-medium text-n-blue-11 hover:underline"
            >
              <span class="i-lucide-braces size-3.5 shrink-0" />
              {{ t('INTEGRATION_SETTINGS.API_MCP.API.REFERENCE_LINK') }}
              <span class="i-lucide-external-link size-3.5 shrink-0" />
            </a>
          </div>
        </section>

        <p
          data-testid="api-mcp-bots"
          class="mb-0 text-sm break-words text-n-slate-11"
        >
          {{ t('INTEGRATION_SETTINGS.API_MCP.BOTS_HINT') }}
          <RouterLink
            :to="accountScopedRoute('agent_bots')"
            class="font-medium underline text-n-blue-11"
          >
            {{ t('INTEGRATION_SETTINGS.API_MCP.BOTS_LINK') }}
          </RouterLink>
        </p>
      </div>
    </template>
  </SettingsLayout>
</template>
