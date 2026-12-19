<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { nextStepText } from '../helpers/runs';

// What a follow-up in progress does next and when: one line, the text of the
// message and a warning when the WhatsApp window will be closed by then.
const props = defineProps({
  run: { type: Object, required: true },
});

const { t, locale } = useI18n();

const line = computed(() =>
  nextStepText(props.run, { t, locale: locale.value })
);
const preview = computed(() => props.run.next_step?.preview);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-0.5" data-test="next-step">
    <span class="text-xs break-words text-n-slate-12">{{ line }}</span>
    <span
      v-if="preview"
      class="text-xs break-words line-clamp-2 text-n-slate-11"
      data-test="next-step-preview"
    >
      {{ preview }}
    </span>
    <span
      v-if="run.next_step?.window_closed"
      class="text-xs break-words text-n-amber-11"
      data-test="next-step-window"
    >
      {{ t('CRM_FOLLOWUPS.NEXT_STEP.WINDOW_CLOSED') }}
    </span>
  </div>
</template>
