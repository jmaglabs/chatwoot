<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useRouteAccess } from 'dashboard/components-next/sidebar/provider';
import { ROUTES } from '../helpers';

// The three screens of the Equipe de IA, as links (each has its address).
// Each name may wrap, so the pt-BR names fit a 320px screen.
const { t } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();
const { isAllowed } = useRouteAccess();

const tabs = computed(() =>
  [
    { name: ROUTES.CENTRAL, label: t('CRM_AI_TEAM.TABS.CENTRAL') },
    { name: ROUTES.SETTINGS, label: t('CRM_AI_TEAM.TABS.SETTINGS') },
    { name: ROUTES.ACTIVITY, label: t('CRM_AI_TEAM.TABS.ACTIVITY') },
  ]
    .map(tab => ({ ...tab, to: accountScopedRoute(tab.name) }))
    .filter(tab => isAllowed(tab.to))
);
</script>

<template>
  <nav
    v-if="tabs.length > 1"
    class="grid w-full grid-cols-3 gap-1 p-0.5 rounded-lg sm:flex sm:flex-wrap sm:w-auto bg-n-alpha-1 dark:bg-n-solid-1"
    :aria-label="t('CRM_AI_TEAM.SIDEBAR')"
  >
    <RouterLink
      v-for="tab in tabs"
      :key="tab.name"
      :to="tab.to"
      :aria-current="route.name === tab.name ? 'page' : undefined"
      :data-testid="`ai-team-tab-${tab.name}`"
      class="flex items-center justify-center px-3 py-1.5 text-sm leading-tight text-center break-words rounded-md outline outline-1 transition-colors duration-200 hover:text-n-brand"
      :class="
        route.name === tab.name
          ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
          : 'bg-transparent text-n-slate-10 outline-transparent'
      "
    >
      {{ tab.label }}
    </RouterLink>
  </nav>
</template>
