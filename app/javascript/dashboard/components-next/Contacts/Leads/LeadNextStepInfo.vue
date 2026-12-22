<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { formatDateTime } from 'dashboard/routes/dashboard/crm/funnels/helpers/time';

// Next step of a lead in the leads list: what and when, with a late one in red.
const props = defineProps({
  leadMark: { type: Object, required: true },
});

const { t, locale } = useI18n();

const when = computed(() =>
  props.leadMark.nextStepAt
    ? formatDateTime(locale.value, props.leadMark.nextStepAt)
    : ''
);
</script>

<template>
  <div class="flex flex-col min-w-0 text-sm" data-testid="lead-next-step">
    <span v-if="leadMark.nextStep" class="break-words text-n-slate-12">
      {{ leadMark.nextStep }}
    </span>
    <span
      v-if="when"
      class="inline-flex items-center gap-1 text-xs"
      :class="leadMark.nextStepOverdue ? 'text-n-ruby-11' : 'text-n-slate-11'"
      data-testid="lead-next-step-at"
    >
      <span
        v-if="leadMark.nextStepOverdue"
        class="i-lucide-alarm-clock size-3.5 shrink-0"
        aria-hidden="true"
      />
      {{
        leadMark.nextStepOverdue
          ? t('CRM_LEADS.LIST.NEXT_STEP_OVERDUE', { date: when })
          : when
      }}
    </span>
  </div>
</template>
