<script setup>
import { useI18n } from 'vue-i18n';

defineProps({ rating: { type: Number, required: true } });

const STARS = 5;
const { t } = useI18n();
</script>

<template>
  <span
    role="img"
    class="inline-flex shrink-0 gap-0.5"
    :aria-label="
      t('GOOGLE_BUSINESS.REVIEWS.STARS', { count: rating, total: STARS })
    "
    data-testid="google-review-stars"
  >
    <span
      v-for="star in STARS"
      :key="star"
      class="i-ri-star-fill size-4"
      :class="star <= rating ? 'text-n-amber-9' : 'text-n-slate-6'"
    />
  </span>
</template>
