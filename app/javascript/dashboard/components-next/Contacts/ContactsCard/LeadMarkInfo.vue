<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import { formatDateTime } from 'dashboard/routes/dashboard/crm/funnels/helpers/time';

// Since when the contact is a lead and where the mark came from.
const props = defineProps({
  leadMark: { type: Object, required: true },
  // In a table the column already says "Lead since": only the day and the origin, stacked.
  stacked: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const { originText } = useLeadMark();

const markedAt = computed(() =>
  t('CRM_LEADS.LIST.MARKED_AT', {
    date: formatDateTime(locale.value, props.leadMark.markedAt),
  })
);
const day = computed(() =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'medium',
  }).format(new Date(props.leadMark.markedAt))
);
const origin = computed(() =>
  originText(props.leadMark.origin, props.leadMark.originName)
);
</script>

<template>
  <div
    v-if="stacked"
    class="flex flex-col text-sm text-n-slate-11"
    data-testid="lead-mark-info"
  >
    <span>{{ day }}</span>
    <span class="text-xs break-words">{{ origin }}</span>
  </div>
  <div
    v-else
    class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-n-slate-11"
    data-testid="lead-mark-info"
  >
    <span class="inline-flex items-center gap-1">
      <span class="i-lucide-user-star size-3.5 shrink-0 text-n-slate-10" />
      {{ markedAt }}
    </span>
    <div class="hidden w-px h-3 bg-n-slate-6 sm:block" />
    <span class="min-w-0 break-words">{{ origin }}</span>
  </div>
</template>
