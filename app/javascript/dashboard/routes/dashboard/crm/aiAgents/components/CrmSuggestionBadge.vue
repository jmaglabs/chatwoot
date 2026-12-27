<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// What approving the suggestion saves, in the words the rest of the page uses.
const props = defineProps({
  suggestion: { type: Object, required: true },
});

const { t } = useI18n();

const BADGES = {
  knowledge: {
    testId: 'suggestion-article-badge',
    color: 'bg-n-blue-4 text-n-blue-12',
    label: () => t('CRM_KNOWLEDGE_SUGGESTIONS.ARTICLE_BADGE'),
  },
  canned_response: {
    testId: 'suggestion-reply-badge',
    color: 'bg-n-teal-4 text-n-teal-12',
    label: () => t('CRM_KNOWLEDGE_SUGGESTIONS.REPLY_BADGE'),
  },
  company_memory: {
    testId: 'suggestion-company-badge',
    color: 'bg-n-amber-4 text-n-amber-12',
    label: () => t('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_BADGE'),
  },
  instruction: {
    testId: 'suggestion-instruction-badge',
    color: 'bg-n-violet-4 text-n-violet-12',
    label: ({ crm_ai_agent: agent }) =>
      t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_FOR', {
        name: agent?.name || t('CRM_KNOWLEDGE_SUGGESTIONS.NO_AGENT'),
      }),
  },
  contact_memory: {
    testId: 'suggestion-memory-badge',
    color: 'bg-n-slate-4 text-n-slate-12',
    label: ({ contact_name: name }) =>
      t('CRM_KNOWLEDGE_SUGGESTIONS.MEMORY_FOR', {
        name: name || t('CRM_KNOWLEDGE_SUGGESTIONS.NO_NAME'),
      }),
  },
};

const badge = computed(() => BADGES[props.suggestion.kind] || BADGES.knowledge);
</script>

<template>
  <span
    class="self-start max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md"
    :class="badge.color"
    :data-testid="badge.testId"
  >
    {{ badge.label(suggestion) }}
  </span>
</template>
