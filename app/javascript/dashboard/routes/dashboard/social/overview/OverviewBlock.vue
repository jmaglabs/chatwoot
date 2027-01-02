<script setup>
// A part of the overview (a network, the ads, the automations): its name, a
// line on where the numbers come from and the way to its page.
import { RouterLink } from 'vue-router';
import Icon from 'next/icon/Icon.vue';

defineProps({
  title: { type: String, required: true },
  icon: { type: String, default: '' },
  hint: { type: String, default: '' },
  // Null for who cannot open the page: the numbers stay, without the link.
  to: { type: Object, default: null },
  linkLabel: { type: String, default: '' },
});
</script>

<template>
  <section class="flex flex-col min-w-0 gap-3">
    <header class="flex flex-col min-w-0 gap-1">
      <div
        class="flex flex-wrap items-center justify-between min-w-0 gap-x-4 gap-y-1"
      >
        <h3
          class="flex items-center min-w-0 gap-2 m-0 text-base font-medium text-n-slate-12"
        >
          <Icon
            v-if="icon"
            :icon="icon"
            class="flex-shrink-0 size-4 text-n-slate-11"
          />
          <span class="min-w-0 break-words">{{ title }}</span>
        </h3>
        <RouterLink
          v-if="to"
          :to="to"
          class="inline-flex items-center gap-1 text-sm font-medium text-n-brand hover:underline"
          data-overview-link
        >
          {{ linkLabel }}
          <span
            class="flex-shrink-0 i-lucide-arrow-right size-3.5 rtl:rotate-180"
          />
        </RouterLink>
      </div>
      <p v-if="hint" class="m-0 text-xs break-words text-n-slate-11">
        {{ hint }}
      </p>
    </header>
    <slot />
  </section>
</template>
