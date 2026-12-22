<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { AI_SETTINGS_TABS } from './helpers';

// The tabs of Configurações da IA, as links (?tab=), with the look of the
// Equipe de IA tabs. They sit in the header, so changing tabs moves nothing.
// Each name may wrap, so the pt-BR names fit a 320px screen.
defineProps({
  active: { type: String, required: true },
});

const { t } = useI18n();
const route = useRoute();

const tabs = computed(() =>
  AI_SETTINGS_TABS.map(id => ({
    id,
    label: t(`CRM_AI.SETTINGS_PAGE.TABS.${id.toUpperCase()}`),
    to: { path: route.path, query: { ...route.query, tab: id } },
  }))
);
</script>

<template>
  <nav
    class="grid w-full grid-cols-3 gap-1 p-0.5 mt-2 rounded-lg sm:flex sm:flex-wrap sm:w-auto bg-n-alpha-1 dark:bg-n-solid-1"
    :aria-label="t('CRM_AI.SETTINGS_PAGE.TABS.LABEL')"
    data-testid="ai-settings-tabs"
  >
    <RouterLink
      v-for="tab in tabs"
      :key="tab.id"
      :to="tab.to"
      :aria-current="active === tab.id ? 'page' : undefined"
      :data-testid="`ai-settings-tab-${tab.id}`"
      class="flex items-center justify-center min-w-0 px-3 py-1.5 text-sm leading-tight text-center break-words rounded-md outline outline-1 transition-colors duration-200 hover:text-n-brand"
      :class="
        active === tab.id
          ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
          : 'bg-transparent text-n-slate-10 outline-transparent'
      "
    >
      {{ tab.label }}
    </RouterLink>
  </nav>
</template>
