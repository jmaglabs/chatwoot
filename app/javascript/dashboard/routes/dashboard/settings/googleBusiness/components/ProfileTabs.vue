<script setup>
// The tabs of a profile, as links, with the look of the ones of Configurações
// da IA. Each name may wrap, so the pt-BR names fit a 320px screen.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { PROFILE_TABS } from '../helpers';

defineProps({
  active: { type: String, required: true },
});

const { t } = useI18n();
const route = useRoute();

const tabs = computed(() =>
  PROFILE_TABS.map(id => ({
    id,
    label: t(`GOOGLE_BUSINESS.TABS.${id.toUpperCase()}`),
    to: { path: route.path, query: { tab: id } },
  }))
);
</script>

<template>
  <nav
    class="grid w-full grid-cols-3 gap-1 p-0.5 mt-2 rounded-lg sm:flex sm:flex-wrap sm:w-fit bg-n-alpha-1 dark:bg-n-solid-1"
    :aria-label="t('GOOGLE_BUSINESS.TABS.LABEL')"
    data-testid="google-business-tabs"
  >
    <RouterLink
      v-for="tab in tabs"
      :key="tab.id"
      :to="tab.to"
      :aria-current="active === tab.id ? 'page' : undefined"
      :data-testid="`google-business-tab-${tab.id}`"
      class="flex items-center justify-center min-w-0 px-3 py-1.5 text-sm leading-tight text-center break-words rounded-md outline outline-1 transition-colors duration-200 hover:text-n-brand"
      :class="
        active === tab.id
          ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
          : 'bg-transparent text-n-slate-11 outline-transparent'
      "
    >
      {{ tab.label }}
    </RouterLink>
  </nav>
</template>
