<script setup>
// One group of "Precisa de você": its name, how many wait and the way to the
// screen they come from.
import { useI18n } from 'vue-i18n';

defineProps({
  title: { type: String, required: true },
  // { count, more } once read; more: there are others not read yet.
  state: { type: Object, default: null },
  // The screen of these items, when they have one of their own.
  to: { type: Object, default: null },
});

const { t } = useI18n();
</script>

<template>
  <section class="flex flex-col min-w-0 gap-3">
    <header class="flex flex-wrap items-center gap-x-2 gap-y-1">
      <h2 class="min-w-0 m-0 text-base font-medium break-words text-n-slate-12">
        {{ title }}
      </h2>
      <span
        v-if="state?.count"
        class="px-1.5 text-xs font-medium rounded-md bg-n-blue-3 text-n-blue-11"
        data-testid="needs-you-count"
      >
        {{ state.more ? `${state.count}+` : state.count }}
      </span>
      <RouterLink
        v-if="to"
        :to="to"
        class="text-sm ms-auto text-n-blue-11 hover:underline"
      >
        {{ t('NEEDS_YOU.SEE_ALL') }}
      </RouterLink>
    </header>
    <slot />
  </section>
</template>
