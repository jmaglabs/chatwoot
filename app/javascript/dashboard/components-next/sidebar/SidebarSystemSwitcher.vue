<script setup>
// The way from one system to the others: it opens the choice of the system,
// the page shown after every login. Only for someone with more than one.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCurrentSystem } from 'dashboard/composables/useSystems';
import Icon from 'next/icon/Icon.vue';

defineProps({
  // A row of the menu of a phone; without it, one place of the rail.
  isRow: { type: Boolean, default: false },
});

const { t } = useI18n();
const { canSwitch, currentSystem, chooserRoute } = useCurrentSystem();

const currentName = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`ACCOUNT_SYSTEMS.NAMES.${currentSystem.value.toUpperCase()}`)
);
const whereText = computed(() =>
  t('ACCOUNT_SYSTEMS.SWITCHER.CURRENT', { system: currentName.value })
);
</script>

<template>
  <RouterLink
    v-if="canSwitch && isRow"
    :to="chooserRoute"
    class="flex items-center gap-3 px-2.5 py-2.5 min-w-0 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak text-n-slate-12 hover:bg-n-alpha-2"
    data-system-switcher
  >
    <Icon
      icon="i-lucide-layout-grid"
      class="flex-shrink-0 size-5 text-n-slate-11"
    />
    <span class="flex flex-col flex-1 min-w-0 gap-0.5">
      <span class="text-base break-words">
        {{ t('ACCOUNT_SYSTEMS.SWITCHER.TITLE') }}
      </span>
      <span class="text-sm break-words text-n-slate-11">
        {{ whereText }}
      </span>
    </span>
    <span
      class="flex-shrink-0 i-lucide-arrow-right rtl:i-lucide-arrow-left size-4 text-n-slate-10"
    />
  </RouterLink>
  <RouterLink
    v-else-if="canSwitch"
    :to="chooserRoute"
    :title="`${t('ACCOUNT_SYSTEMS.SWITCHER.TITLE')} · ${whereText}`"
    class="flex flex-col items-center w-full min-w-0 gap-1 pt-2 pb-1.5 mb-1 text-center rounded-[10px] outline outline-1 -outline-offset-1 outline-n-weak text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 focus-visible:outline-2 focus-visible:outline-n-brand"
    draggable="false"
    data-system-switcher
  >
    <Icon icon="i-lucide-layout-grid" class="flex-shrink-0 size-5" />
    <span
      class="max-w-full text-[11px] leading-[1.2] tracking-tight break-words"
    >
      {{ t('ACCOUNT_SYSTEMS.SWITCHER.LABEL') }}
    </span>
  </RouterLink>
</template>
