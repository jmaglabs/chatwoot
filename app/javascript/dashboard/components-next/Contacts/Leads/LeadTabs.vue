<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import ListingTabs from 'dashboard/components-next/listing/ListingTabs.vue';
import { LEAD_TABS, LEAD_TEMPERATURES } from './lead';

// Quick filter of the leads page. The board already has a column for each
// situation, so there it filters only by temperature.
const props = defineProps({
  counts: { type: Object, default: null },
  isBoard: { type: Boolean, default: false },
});

const active = defineModel({ type: String, default: '' });

const { t } = useI18n();

const tabs = computed(() => {
  const values = props.isBoard ? ['all', ...LEAD_TEMPERATURES] : LEAD_TABS;
  return values.map((value, index) => ({
    value: index ? value : '',
    label: t(`CRM_LEADS.TABS.${value.toUpperCase()}`),
    count: props.counts?.[value],
  }));
});
</script>

<template>
  <ListingTabs
    v-model="active"
    :tabs="tabs"
    :label="t('CRM_LEADS.TABS.LABEL')"
  />
</template>
