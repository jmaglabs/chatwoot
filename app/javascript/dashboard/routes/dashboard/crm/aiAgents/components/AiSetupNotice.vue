<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Why AI agents cannot answer. NO_KEY has a button to the AI keys in
// Integrações, where the account keeps them; DISABLED is AI paused for the account by support (no button).
defineProps({
  problem: {
    type: String,
    required: true,
    validator: value => ['DISABLED', 'NO_KEY'].includes(value),
  },
});
const { t } = useI18n();
const { accountScopedRoute } = useAccount();
// The AI settings stay with administrators: the roles with ai_agent_manage
// see the warning without the link.
const { isAdmin } = useAdmin();
const keysRoute = {
  ...accountScopedRoute('settings_applications'),
  hash: '#ai',
};
</script>

<template>
  <div
    data-testid="ai-setup-warning"
    role="status"
    class="flex items-start gap-3 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
  >
    <Icon icon="i-lucide-triangle-alert" class="flex-shrink-0 mt-0.5 size-4" />
    <div class="flex flex-col items-start min-w-0 gap-2">
      <p class="mb-0 break-words">
        {{
          problem === 'NO_KEY'
            ? t('CRM_AI_AGENTS.SETUP.NO_KEY')
            : t('CRM_AI_AGENTS.SETUP.DISABLED')
        }}
      </p>
      <router-link
        v-if="isAdmin && problem === 'NO_KEY'"
        data-testid="ai-setup-link"
        :to="keysRoute"
        class="inline-flex items-center px-3 py-1.5 font-medium rounded-lg bg-n-brand text-white hover:no-underline hover:brightness-110"
      >
        {{ t('CRM_AI_AGENTS.SETUP.LINK') }}
      </router-link>
    </div>
  </div>
</template>
