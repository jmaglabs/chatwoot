<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import LeadBadge from './LeadBadge.vue';

// The badge of a lead as a button: opens the other situations or temperatures.
// Who cannot edit contacts sees only the badge. A temperature set by the system
// (Temperatura automática) shows a small wand and says so to screen readers.
const props = defineProps({
  field: { type: String, required: true }, // status or temperature
  value: { type: String, default: '' },
  name: { type: String, default: '' },
  disabled: { type: Boolean, default: false },
  auto: { type: Boolean, default: false },
});

const emit = defineEmits(['select']);

const { t } = useI18n();
const { can } = usePolicy();
const { fieldText, valueText, leadOptions } = useLeadMark();

const items = computed(() => leadOptions(props.field, props.value));
const label = computed(() =>
  [
    t('CRM_LEADS.PICKER', {
      field: fieldText(props.field),
      value: valueText(props.field, props.value || 'none'),
    }),
    props.auto ? t('CRM_LEADS.TEMPERATURE.AUTO') : '',
    props.name,
  ]
    .filter(Boolean)
    .join(', ')
);

// "Lost" can be chosen again, to correct the reason.
const select = key => {
  if (key === (props.value || 'none') && key !== 'lost') return;
  emit('select', key === 'none' ? '' : key);
};
</script>

<template>
  <RowMenu
    v-if="can('contact_edit')"
    :items="items"
    :label="label"
    :disabled="disabled"
    data-keep-row
    :data-testid="`lead-${field}-picker`"
    @select="select"
  >
    <template #trigger>
      <LeadBadge :field="field" :value="value" />
      <span
        v-if="auto"
        class="i-lucide-wand-sparkles size-3 shrink-0 text-n-slate-10"
        data-testid="lead-temperature-auto"
        aria-hidden="true"
      />
      <Icon icon="i-lucide-chevron-down" class="size-3 shrink-0" />
    </template>
  </RowMenu>
  <span
    v-else
    class="inline-flex items-center gap-1"
    :title="auto ? t('CRM_LEADS.TEMPERATURE.AUTO') : undefined"
  >
    <LeadBadge :field="field" :value="value" />
    <span
      v-if="auto"
      class="i-lucide-wand-sparkles size-3 shrink-0 text-n-slate-10"
      data-testid="lead-temperature-auto"
      aria-hidden="true"
    />
  </span>
</template>
