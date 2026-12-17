<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAPI from 'dashboard/api/crmAi';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { ROUTES, TABS, setupProblem } from '../helpers';

// Tells the admin why agents will not answer: no budget, no key or AI paused
// for the account by support. The budget is set by the platform administrator
// (Super Admin), so that warning has no link to change it.
const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const settings = ref(null);

const problem = computed(() => setupProblem(settings.value));

onMounted(async () => {
  try {
    const { data } = await CrmAiAPI.getSettings();
    settings.value = data;
  } catch (error) {
    settings.value = null;
  }
});
</script>

<template>
  <div
    v-if="problem"
    data-testid="ai-setup-warning"
    role="status"
    class="flex items-start gap-3 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
  >
    <Icon icon="i-lucide-triangle-alert" class="flex-shrink-0 mt-0.5 size-4" />
    <p class="mb-0">
      {{ t(`CRM_AI_AGENTS.SETUP.${problem}`) }}
      <span v-if="problem === 'NO_BUDGET'" data-testid="ai-setup-budget-hint">
        {{ t('CRM_AI_AGENTS.SETUP.NO_BUDGET_HINT') }}
      </span>
      <router-link
        v-else
        :to="accountScopedRoute(ROUTES.INDEX, {}, { tab: TABS.COSTS })"
        class="font-medium underline"
      >
        {{ t('CRM_AI_AGENTS.SETUP.LINK') }}
      </router-link>
    </p>
  </div>
</template>
