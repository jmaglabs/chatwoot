<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { DUE_STATES, dueState, formatDate } from '../helpers/time';

// Rendered only for tasks with a due date (the card checks it first).
const props = defineProps({
  dueAt: { type: String, required: true },
  closed: { type: Boolean, default: false },
});

const { t, locale } = useI18n();

const state = computed(() => dueState(props.dueAt, { closed: props.closed }));

// Red only for late tasks and amber only for tasks due today; everything else
// stays neutral.
const toneClass = computed(() => {
  if (state.value === DUE_STATES.OVERDUE) return 'bg-n-ruby-3 text-n-ruby-11';
  if (state.value === DUE_STATES.TODAY) return 'bg-n-amber-3 text-n-amber-11';
  return 'bg-n-alpha-2 text-n-slate-11';
});

const text = computed(() => {
  if (state.value === DUE_STATES.TODAY) {
    return formatDate(locale.value, props.dueAt, {
      day: undefined,
      month: undefined,
      hour: '2-digit',
      minute: '2-digit',
    });
  }
  return formatDate(locale.value, props.dueAt);
});

const title = computed(() => {
  const date = formatDate(locale.value, props.dueAt, {
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
  if (state.value === DUE_STATES.OVERDUE) {
    return t('CRM_FUNNELS.CARD.OVERDUE', { date });
  }
  if (state.value === DUE_STATES.TODAY) {
    return t('CRM_FUNNELS.CARD.DUE_TODAY', { date });
  }
  return t('CRM_FUNNELS.CARD.DUE', { date });
});
</script>

<template>
  <span
    class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-xs font-medium"
    :class="toneClass"
    :title="title"
    :data-due-state="state"
  >
    <Icon icon="i-lucide-calendar-clock" class="size-3 flex-shrink-0" />
    <span aria-hidden="true">{{ text }}</span>
    <span class="sr-only">{{ title }}</span>
  </span>
</template>
