<script setup>
// The first photo or video of a post made here; without one, an icon.
import MediaPreview from './MediaPreview.vue';

defineProps({
  publication: { type: Object, required: true },
});
</script>

<template>
  <MediaPreview
    v-if="publication.files.length"
    :file="publication.files[0]"
    class="rounded-lg"
  />
  <span
    v-else
    class="flex items-center justify-center rounded-lg bg-n-alpha-2 text-n-slate-11"
  >
    <span
      class="size-5"
      :class="publication.link ? 'i-lucide-link' : 'i-lucide-align-left'"
    />
  </span>
</template>
