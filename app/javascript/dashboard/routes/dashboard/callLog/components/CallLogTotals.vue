<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';

// Numbers of the calls that match the filters, also the ones in other pages.
const props = defineProps({
  totals: { type: Object, required: true },
});

const { t } = useI18n();
const { formatFullNumber } = useNumberFormatter();

const items = computed(() => {
  const { total, answered, missed, avg_duration: average } = props.totals;
  return [
    ['TOTAL', formatFullNumber(total)],
    ['ANSWERED', formatFullNumber(answered)],
    ['MISSED', formatFullNumber(missed)],
    [
      'AVERAGE',
      average ? formatCallDuration(average) : t('CALL_LOG.TOTALS.NO_AVERAGE'),
    ],
  ].map(([key, value]) => ({
    key,
    value,
    label: t(`CALL_LOG.TOTALS.${key}`),
  }));
});
</script>

<template>
  <dl
    class="flex flex-wrap m-0 gap-x-4 sm:gap-x-6 gap-y-1"
    data-testid="call-log-totals"
  >
    <div
      v-for="item in items"
      :key="item.key"
      class="flex flex-wrap items-baseline min-w-0 gap-x-1.5"
      :data-testid="`call-log-total-${item.key.toLowerCase()}`"
    >
      <dt class="text-sm text-n-slate-11">{{ item.label }}</dt>
      <dd
        class="m-0 text-sm font-medium sm:text-base tabular-nums text-n-slate-12"
      >
        {{ item.value }}
      </dd>
    </div>
  </dl>
</template>
