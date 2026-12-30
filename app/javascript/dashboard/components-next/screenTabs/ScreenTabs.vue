<script setup>
// Links between the screens that share one item of the side menu. Each tab is
// an address of its own; a person with a single tab sees no tabs at all.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useScreenTabs } from 'dashboard/composables/useScreenTabs';
import { SCREEN_TABS } from 'dashboard/helper/screenTabs';

const props = defineProps({
  group: {
    type: String,
    required: true,
    validator: value => value in SCREEN_TABS,
  },
});

const { t } = useI18n();
const route = useRoute();
const { tabsOf } = useScreenTabs();

const tabs = computed(() => tabsOf(props.group));
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <nav
    v-if="tabs.length > 1"
    class="flex flex-wrap w-full min-w-0 gap-x-5 border-b border-n-weak"
    :aria-label="t('NAV_HUB.AREAS.TABS')"
    data-screen-tabs
  >
    <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
    <RouterLink
      v-for="tab in tabs"
      :key="tab.route"
      :to="tab.to"
      :aria-current="route.name === tab.route ? 'page' : undefined"
      :data-testid="`screen-tab-${tab.route}`"
      class="py-2 -mb-px text-sm border-b-2 min-w-0 break-words"
      :class="
        route.name === tab.route
          ? 'border-n-brand text-n-blue-11 font-medium'
          : 'border-transparent text-n-slate-11 hover:text-n-slate-12'
      "
    >
      {{ t(tab.label) }}
    </RouterLink>
    <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
  </nav>
</template>
