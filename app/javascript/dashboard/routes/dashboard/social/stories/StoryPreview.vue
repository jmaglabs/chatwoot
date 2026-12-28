<script setup>
// About how a story will look on the phone.
import { useI18n } from 'vue-i18n';
import AdPicture from '../../crm/ads/AdPicture.vue';

defineProps({
  file: { type: Object, default: null },
  imageFormat: { type: String, required: true },
  emptyText: { type: String, required: true },
});

const { t } = useI18n();
</script>

<template>
  <section
    class="flex flex-col items-center gap-3"
    :aria-label="t('SOCIAL_STORIES.PREVIEW.TITLE')"
  >
    <h3 class="self-start mb-0 text-heading-3 text-n-slate-12">
      {{ t('SOCIAL_STORIES.PREVIEW.TITLE') }}
    </h3>
    <div
      class="w-full overflow-hidden max-w-56 aspect-[9/16] rounded-2xl"
      :class="file ? 'bg-n-black' : 'bg-n-alpha-2'"
      data-testid="story-preview"
    >
      <video
        v-if="file?.kind === 'video'"
        :key="file.id"
        :src="`${file.url}#t=0.1`"
        controls
        playsinline
        preload="metadata"
        class="object-contain w-full h-full"
      />
      <AdPicture
        v-else-if="file"
        :src="file.url"
        class="w-full h-full !bg-n-black"
        :class="imageFormat === 'fill' ? '!object-cover' : '!object-contain'"
      />
      <p
        v-else
        class="flex items-center justify-center h-full p-4 mb-0 text-sm text-center break-words text-n-slate-11"
      >
        {{ emptyText }}
      </p>
    </div>
    <p v-if="file" class="mb-0 text-xs text-n-slate-11">
      {{ t('SOCIAL_STORIES.PREVIEW.HINT') }}
    </p>
  </section>
</template>
