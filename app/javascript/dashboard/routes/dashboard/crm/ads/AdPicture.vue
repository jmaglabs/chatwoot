<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';

// Picture of an ad, or an empty tile when there is none or it is broken.
const props = defineProps({
  src: { type: String, default: '' },
});

const { t } = useI18n();
const failed = ref(false);

watch(
  () => props.src,
  () => {
    failed.value = false;
  }
);
</script>

<template>
  <img
    v-if="src && !failed"
    :src="src"
    alt=""
    loading="lazy"
    class="object-cover bg-n-alpha-2"
    @error="failed = true"
  />
  <span
    v-else
    role="img"
    :aria-label="t('CRM_ADS.PICTURE_UNAVAILABLE')"
    :title="t('CRM_ADS.PICTURE_UNAVAILABLE')"
    data-testid="ad-picture-empty"
    class="flex items-center justify-center bg-n-alpha-2 text-n-slate-10"
  >
    <span class="i-lucide-image-off size-5" />
  </span>
</template>
