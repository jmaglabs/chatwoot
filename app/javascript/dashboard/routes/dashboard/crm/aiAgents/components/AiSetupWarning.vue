<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAPI from 'dashboard/api/crmAi';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { AI_SETTINGS_ROUTE, setupProblem } from '../helpers';

// Tells the admin why agents will not answer: no API key of the account (link
// to Settings > Inteligência artificial) or AI paused for the account by support (no link).
const emit = defineEmits(['loaded']);
const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const settings = ref(null);

const problem = computed(() => setupProblem(settings.value));

onMounted(async () => {
  try {
    const { data } = await CrmAiAPI.getSettings();
    settings.value = data;
    emit('loaded', data);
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
      <router-link
        v-if="problem === 'NO_KEY'"
        data-testid="ai-setup-link"
        :to="accountScopedRoute(AI_SETTINGS_ROUTE)"
        class="font-medium underline"
      >
        {{ t('CRM_AI_AGENTS.SETUP.LINK') }}
      </router-link>
    </p>
  </div>
</template>
