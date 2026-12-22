<script setup>
// Same shell as the native settings pages (SettingsWrapper + SettingsLayout):
// surface-1 background, centred max-w-5xl column and BaseSettingsHeader.
import BaseSettingsHeader from '../../settings/components/BaseSettingsHeader.vue';

defineProps({
  title: { type: String, default: '' },
  description: { type: String, default: '' },
  backUrl: { type: [String, Object], default: '' },
  backLabel: { type: String, default: '' },
  // Keeps room for the scrollbar even when the page does not scroll, so pages
  // shown one after the other (tabs) keep the same width.
  stableScrollbar: { type: Boolean, default: false },
});
</script>

<template>
  <!-- On phones the floating menu button covers the last 72px of the screen. -->
  <div
    class="flex flex-col w-full h-full min-w-0 m-0 pb-24 md:pb-8 pt-4 px-4 sm:px-6 overflow-auto bg-n-surface-1"
    :class="{ '[scrollbar-gutter:stable]': stableScrollbar }"
  >
    <div class="flex flex-col w-full max-w-5xl gap-4 mx-auto font-inter">
      <!-- Same look as the native BackButton, but as a link to a fixed route. -->
      <RouterLink
        v-if="backLabel && backUrl"
        :to="backUrl"
        class="flex items-center self-start my-1 text-sm text-n-slate-11 hover:text-n-slate-12"
      >
        <span class="i-lucide-chevron-left -ml-1 text-lg rtl:rotate-180" />
        {{ backLabel }}
      </RouterLink>
      <BaseSettingsHeader :title="title" :description="description">
        <template v-if="$slots.meta" #meta>
          <slot name="meta" />
        </template>
        <template v-if="$slots.tabs" #tabs>
          <div class="flex flex-wrap items-center gap-2 min-w-0">
            <slot name="tabs" />
          </div>
        </template>
        <template v-if="$slots.actions" #actions>
          <!-- The native actions row never shrinks; on phones let the buttons
               wrap inside the screen width (minus the px-4 padding) instead
               of pushing the page sideways. -->
          <div
            class="flex flex-wrap items-center gap-3 max-w-[calc(100vw-2rem)] sm:max-w-none"
          >
            <slot name="actions" />
          </div>
        </template>
      </BaseSettingsHeader>
      <main class="flex flex-col min-w-0 gap-4">
        <slot />
      </main>
    </div>
  </div>
</template>
