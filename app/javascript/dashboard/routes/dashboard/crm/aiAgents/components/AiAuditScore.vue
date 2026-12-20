<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { SCORE_CLASSES, scoreText, scoreTone } from '../audit';

// A 0-10 score of the audit, colored by how good it is.
const props = defineProps({
  score: { type: Number, default: null },
  large: { type: Boolean, default: false },
});

const { t, locale } = useI18n();

const tone = computed(() => scoreTone(props.score));
const label = computed(() =>
  props.score === null
    ? t('CRM_AI_AUDIT.SCORE.NONE')
    : t('CRM_AI_AUDIT.SCORE.LABEL', {
        score: scoreText(props.score, locale.value),
      })
);
</script>

<template>
  <span
    data-testid="audit-score"
    class="inline-flex items-center justify-center font-medium rounded-md shrink-0 tabular-nums"
    :class="[
      SCORE_CLASSES[tone],
      large ? 'px-3 py-1 text-xl' : 'px-2 py-0.5 text-xs',
    ]"
    :aria-label="label"
    :title="label"
  >
    {{ scoreText(score, locale) }}
  </span>
</template>
