<script setup>
import { useI18n } from 'vue-i18n';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';

// The subject of one item, small enough for a row of the list: choosing files
// it at once.
defineProps({
  subject: { type: String, default: null },
  // Names the item for who does not see the row.
  name: { type: String, required: true },
  disabled: { type: Boolean, default: false },
});
const emit = defineEmits(['change']);

const { t } = useI18n();
const { options } = useKnowledgeSubjects();
</script>

<template>
  <span class="relative inline-flex items-center max-w-full min-w-0">
    <span
      class="absolute pointer-events-none i-lucide-tag size-3 start-2 text-n-slate-11"
      aria-hidden="true"
    />
    <select
      :value="subject || ''"
      :disabled="disabled"
      :aria-label="t('CRM_AI_KNOWLEDGE.SUBJECT_OF', { name })"
      data-testid="knowledge-subject"
      class="appearance-none bg-none !w-auto max-w-full !h-6 !mb-0 !py-0 !ps-6 !pe-6 text-xs truncate rounded-lg border-0 outline outline-1 -outline-offset-1 outline-n-weak hover:outline-n-slate-6 focus-visible:outline-n-brand bg-n-surface-1 cursor-pointer disabled:cursor-not-allowed disabled:opacity-60"
      :class="subject ? 'text-n-slate-12' : 'text-n-slate-11'"
      @change="event => emit('change', event.target.value || null)"
    >
      <option
        v-for="option in options"
        :key="option.value"
        :value="option.value"
      >
        {{ option.label }}
      </option>
    </select>
    <span
      class="absolute pointer-events-none i-lucide-chevron-down size-3 end-2 text-n-slate-11"
      aria-hidden="true"
    />
  </span>
</template>
