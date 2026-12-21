<script setup>
import { computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import DurationInput from 'dashboard/components-next/input/DurationInput.vue';
import {
  MAX_SILENCE_MINUTES,
  MINUTES_PER_UNIT,
  silenceMinutes,
} from 'dashboard/helper/macroSilenceHelper';

const DEFAULT_PARAMS = ['1', 'hours'];

// ['2', 'hours']: how the macro keeps the time.
const params = defineModel({ type: Array, default: () => [] });

const { t } = useI18n();

// Changing the unit keeps the number: 2 hours becomes 2 days.
const unit = computed({
  get: () => params.value[1] || DEFAULT_PARAMS[1],
  set: value => {
    params.value = [params.value[0] ?? '', value];
  },
});

const minutes = computed({
  get: () => silenceMinutes(params.value),
  set: value => {
    const amount = value === null ? '' : value / MINUTES_PER_UNIT[unit.value];
    params.value = [String(amount), unit.value];
  },
});

onMounted(() => {
  if (!params.value.length) params.value = [...DEFAULT_PARAMS];
});
</script>

<template>
  <div class="flex flex-col gap-2 min-w-0">
    <div
      role="group"
      :aria-label="t('MACROS.SILENCE.AMOUNT')"
      class="flex items-center w-full max-w-64 gap-2"
    >
      <DurationInput
        v-model="minutes"
        v-model:unit="unit"
        :min="MINUTES_PER_UNIT[unit]"
        :max="MAX_SILENCE_MINUTES"
      />
    </div>
    <p class="mb-0 text-xs text-n-slate-11">{{ t('MACROS.SILENCE.HINT') }}</p>
  </div>
</template>
