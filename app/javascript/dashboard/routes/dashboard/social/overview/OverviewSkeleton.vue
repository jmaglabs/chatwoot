<script setup>
// The shape of the overview while its numbers load: what waits for the
// person ('now') and the numbers of the period ('period'). Only the first
// one speaks to a screen reader.
import { useI18n } from 'vue-i18n';

defineProps({
  part: { type: String, default: 'now' },
});

const { t } = useI18n();
</script>

<template>
  <div
    v-if="part === 'now'"
    role="status"
    :aria-label="t('SOCIAL_OVERVIEW.LOADING')"
    class="flex flex-col gap-3"
    data-overview-skeleton
  >
    <div class="w-48 h-5 max-w-full rounded bg-n-slate-3 animate-pulse" />
    <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
      <div
        v-for="tile in 3"
        :key="tile"
        class="h-16 rounded-xl bg-n-slate-3 animate-pulse"
      />
    </div>
  </div>
  <div v-else aria-hidden="true" class="flex flex-col gap-3">
    <div class="w-40 h-5 max-w-full rounded bg-n-slate-3 animate-pulse" />
    <div class="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
      <div
        v-for="tile in 5"
        :key="tile"
        class="h-24 rounded-xl bg-n-slate-3 animate-pulse last:col-span-2 sm:last:col-span-1"
      />
    </div>
    <div class="grid gap-3 lg:grid-cols-2">
      <div
        v-for="card in 2"
        :key="card"
        class="h-64 rounded-xl bg-n-slate-3 animate-pulse"
      />
    </div>
  </div>
</template>
