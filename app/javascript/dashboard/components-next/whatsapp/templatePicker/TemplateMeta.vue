<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { templateCategoryLabel } from 'dashboard/routes/dashboard/settings/templates/templateUtils';
import { isFlowTemplate, languageLabel } from './helpers';

const props = defineProps({
  template: { type: Object, required: true },
  // The whole list, to tell apart the same template in two countries.
  templates: { type: Array, default: () => [] },
});

const { t, locale } = useI18n();

const details = computed(() =>
  [
    props.template.category &&
      templateCategoryLabel(t, props.template.category),
    languageLabel(props.template, locale.value, props.templates),
  ]
    .filter(Boolean)
    .join(' · ')
);
</script>

<template>
  <span class="flex flex-wrap items-center gap-x-2 gap-y-1 min-w-0">
    <span class="text-xs text-n-slate-11">{{ details }}</span>
    <span
      v-if="isFlowTemplate(template)"
      class="inline-flex items-center gap-1 px-1.5 py-0.5 text-xs rounded-md bg-n-blue-3 text-n-blue-11"
      data-test-id="template-flow-chip"
    >
      <span class="i-lucide-clipboard-list size-3" />
      {{ t('WHATSAPP_FLOWS.TEMPLATES.FLOW_CHIP') }}
    </span>
  </span>
</template>
