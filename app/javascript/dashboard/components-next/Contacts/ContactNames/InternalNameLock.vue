<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { contactNames } from 'dashboard/helper/contactNames';

// A lock beside the name in large text when it is the internal name, which
// only the team sees.
const props = defineProps({
  contact: { type: Object, default: null },
});

const { t } = useI18n();
const isInternal = computed(
  () => contactNames(props.contact).source === 'internal'
);
</script>

<template>
  <span
    v-if="isInternal"
    v-tooltip.top="t('CONTACT_NAMES.HINTS.INTERNAL')"
    class="inline-flex shrink-0 align-[-0.0625rem]"
    data-testid="internal-name-lock"
  >
    <span class="i-lucide-lock size-3 text-n-slate-10" aria-hidden="true" />
    <span class="sr-only">{{ t('CONTACT_NAMES.HINTS.INTERNAL') }}</span>
  </span>
</template>
