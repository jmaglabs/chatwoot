<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import ListingTabs from './ListingTabs.vue';

// Quick filter at the top of a list, from the situations that it has.
const props = defineProps({
  situations: { type: Array, required: true },
  type: { type: String, default: 'CONTACT' },
});

const active = defineModel({ type: String, default: '' });

const { t } = useI18n();

const tabs = computed(() => [
  { value: '', label: t(`LISTING.SITUATION.ALL.${props.type}`) },
  ...props.situations.map(situation => {
    const scope = `LISTING.SITUATION.${situation.toUpperCase()}.${props.type}`;
    return {
      value: situation,
      label: t(`${scope}.FILTER`),
      hint: t(`${scope}.HINT`),
    };
  }),
]);
</script>

<template>
  <ListingTabs
    v-model="active"
    :tabs="tabs"
    :label="t('LISTING.SITUATION.FILTER_LABEL')"
  />
</template>
