<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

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
  <div
    role="group"
    :aria-label="t('LISTING.SITUATION.FILTER_LABEL')"
    class="flex flex-wrap gap-1.5"
  >
    <button
      v-for="tab in tabs"
      :key="tab.value"
      v-tooltip="tab.hint"
      type="button"
      class="h-8 px-3 text-sm rounded-lg outline outline-1 -outline-offset-1 focus-visible:outline-2 focus-visible:outline-n-brand"
      :class="
        active === tab.value
          ? 'bg-n-blue-3 text-n-blue-11 outline-n-blue-6 font-medium'
          : 'text-n-slate-11 outline-n-weak hover:bg-n-alpha-2'
      "
      :aria-pressed="active === tab.value"
      @click="active = tab.value"
    >
      {{ tab.label }}
    </button>
  </div>
</template>
