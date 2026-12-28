<script setup>
// A photo of the library, or the first frame of a video.
import AdPicture from '../../crm/ads/AdPicture.vue';

defineProps({
  file: { type: Object, required: true },
});
</script>

<template>
  <!-- #t: Safari draws no frame without a time. -->
  <video
    v-if="file.kind === 'video'"
    :src="`${file.url}#t=0.1`"
    preload="metadata"
    muted
    playsinline
    tabindex="-1"
    aria-hidden="true"
    class="object-cover pointer-events-none bg-n-alpha-2"
  />
  <AdPicture v-else :src="file.thumbnail_url || file.url" />
</template>
