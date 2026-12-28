<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import TemplateBubble from './TemplateBubble.vue';
import TemplateMeta from './TemplateMeta.vue';
import { readableName } from './helpers';

const props = defineProps({
  // { template, recent, total }, from rankTemplates.
  item: { type: Object, required: true },
  templates: { type: Array, default: () => [] },
});

const { t, locale } = useI18n();
const id = useId();

const usageText = computed(() => {
  const { recent, total } = props.item;
  const count = recent || total;
  if (!count) return '';

  const n = new Intl.NumberFormat(locale.value.replace('_', '-')).format(count);
  return recent
    ? t('WHATSAPP_TEMPLATES.PICKER.USED_RECENTLY', { n }, count)
    : t('WHATSAPP_TEMPLATES.PICKER.USED_EVER', { n }, count);
});
</script>

<template>
  <button
    type="button"
    class="flex flex-col w-full h-full gap-2 p-3 text-start transition-colors rounded-xl bg-n-alpha-1 dark:bg-n-alpha-2 outline outline-1 -outline-offset-1 outline-n-weak hover:outline-n-slate-7 hover:bg-n-alpha-2 dark:hover:bg-n-alpha-3 focus-visible:outline-2 focus-visible:outline-n-brand"
    :aria-labelledby="`${id}-name ${id}-meta`"
    :aria-describedby="`${id}-text`"
    :title="item.template.name"
    data-test-id="template-card"
  >
    <span class="flex flex-col w-full min-w-0 gap-0.5">
      <span
        :id="`${id}-name`"
        class="text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12"
      >
        {{ readableName(item.template.name) }}
      </span>
      <span
        :id="`${id}-meta`"
        class="flex flex-wrap items-center justify-between gap-x-3 gap-y-0.5"
      >
        <TemplateMeta :template="item.template" :templates="templates" />
        <span
          v-if="usageText"
          class="text-xs tabular-nums text-n-slate-11"
          data-test-id="template-usage"
        >
          {{ usageText }}
        </span>
      </span>
    </span>
    <TemplateBubble
      :id="`${id}-text`"
      class="flex-1 w-full"
      :template="item.template"
      compact
    />
  </button>
</template>
