<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

const props = defineProps({
  // idle | loading | found | not_found | error | no_data
  status: { type: String, default: 'idle' },
  systemName: { type: String, default: '' },
});

const emit = defineEmits(['open']);
const { t } = useI18n();

const STATES = {
  loading: {
    key: 'LOADING',
    icon: 'i-lucide-loader-circle animate-spin',
    classes: 'bg-n-alpha-2 text-n-slate-11 outline-n-weak',
  },
  found: {
    key: 'FOUND',
    icon: 'i-lucide-badge-check',
    classes: 'bg-n-teal-2 text-n-teal-11 outline-n-teal-4',
  },
  not_found: {
    key: 'NOT_FOUND',
    icon: 'i-lucide-user-x',
    classes: 'bg-n-alpha-2 text-n-slate-11 outline-n-weak',
  },
  error: {
    key: 'ERROR',
    icon: 'i-lucide-triangle-alert',
    classes: 'bg-n-amber-2 text-n-amber-11 outline-n-amber-4',
  },
  no_data: {
    key: 'NO_DATA',
    icon: 'i-lucide-circle-help',
    classes: 'bg-n-alpha-2 text-n-slate-11 outline-n-weak',
  },
};

const state = computed(() => STATES[props.status]);
const system = computed(
  () => props.systemName || t('EXTERNAL_CONTACT_LOOKUP.PANEL.SECTION_FALLBACK')
);
</script>

<template>
  <button
    v-if="state"
    type="button"
    class="inline-flex items-center gap-1 max-w-full min-w-0 min-h-6 px-1.5 py-0.5 rounded-md outline outline-1 -outline-offset-1 text-label-small"
    :class="state.classes"
    :title="t('EXTERNAL_CONTACT_LOOKUP.PANEL.BADGE.OPEN', { system })"
    :aria-label="`${t(`EXTERNAL_CONTACT_LOOKUP.PANEL.BADGE.${state.key}`)} · ${t('EXTERNAL_CONTACT_LOOKUP.PANEL.BADGE.OPEN', { system })}`"
    :data-status="status"
    data-testid="external-lookup-badge"
    @click="emit('open')"
  >
    <span
      class="size-3.5 flex-shrink-0"
      :class="state.icon"
      aria-hidden="true"
    />
    <span class="min-w-0 break-words text-start">
      {{ t(`EXTERNAL_CONTACT_LOOKUP.PANEL.BADGE.${state.key}`) }}
    </span>
  </button>
</template>
