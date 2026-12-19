<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import {
  DEFAULT_SHIFT,
  LIMITS,
  defaultSchedule,
  endsNextDay,
  isWholeDay,
} from '../helpers';

// When the agent answers, in the time zone of the account. Out of hours it
// answers at the next opening, and may tell the customer once that it is closed.
defineProps({
  timeZone: { type: String, default: '' },
  fieldClass: { type: String, required: true },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();

const DAY_INDEXES = [0, 1, 2, 3, 4, 5, 6];
// The days chosen before "always", to bring them back.
const lastSchedule = ref(null);

const hasSchedule = computed(() => Array.isArray(form.value.schedule));
const setMode = custom => {
  if (custom === hasSchedule.value) return;
  if (custom) {
    form.value.schedule = lastSchedule.value || defaultSchedule();
  } else {
    lastSchedule.value = form.value.schedule;
    form.value.schedule = null;
  }
};

const dayName = day => t(`CRM_AI_AGENTS.SCHEDULE.DAYS.${day}`);
const shiftOf = day => form.value.schedule[day];
const replaceDay = (day, shift) => {
  form.value.schedule = form.value.schedule.map((item, index) =>
    index === day ? shift : item
  );
};
const toggleDay = (day, open) => {
  const model = form.value.schedule.find(Boolean) || DEFAULT_SHIFT;
  replaceDay(day, open ? { ...model } : null);
};
const setTime = (day, edge, value) => {
  replaceDay(day, { ...shiftOf(day), [edge]: value || '00:00' });
};

const firstShift = computed(() =>
  hasSchedule.value ? form.value.schedule.find(Boolean) : null
);
const openDays = computed(() =>
  hasSchedule.value ? form.value.schedule.filter(Boolean).length : 0
);
const hasDifferentHours = computed(
  () =>
    openDays.value > 1 &&
    form.value.schedule.some(
      shift =>
        shift &&
        (shift.start !== firstShift.value.start ||
          shift.end !== firstShift.value.end)
    )
);
const sameHours = () => {
  const { start, end } = firstShift.value;
  form.value.schedule = form.value.schedule.map(shift =>
    shift ? { start, end } : null
  );
};

const note = shift => {
  if (isWholeDay(shift)) return t('CRM_AI_AGENTS.SCHEDULE.WHOLE_DAY');
  return endsNextDay(shift) ? t('CRM_AI_AGENTS.SCHEDULE.NEXT_DAY') : '';
};
</script>

<template>
  <section class="flex flex-col gap-3" data-testid="ai-agent-schedule">
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.SCHEDULE.TITLE') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.SCHEDULE.HELP') }}
      </p>
    </div>
    <div class="flex flex-wrap gap-x-6 gap-y-2" role="radiogroup">
      <label
        v-for="custom in [false, true]"
        :key="String(custom)"
        class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          type="radio"
          name="ai-agent-schedule-mode"
          :data-testid="`ai-agent-schedule-${custom ? 'custom' : 'always'}`"
          :checked="hasSchedule === custom"
          @change="setMode(custom)"
        />
        {{
          custom
            ? t('CRM_AI_AGENTS.SCHEDULE.CUSTOM')
            : t('CRM_AI_AGENTS.SCHEDULE.ALWAYS')
        }}
      </label>
    </div>

    <template v-if="hasSchedule">
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="day in DAY_INDEXES"
          :key="day"
          data-testid="ai-agent-schedule-day"
          class="flex flex-wrap items-center px-3 py-2 gap-x-3 gap-y-2"
        >
          <label
            class="flex items-center gap-3 text-sm cursor-pointer w-28 shrink-0 text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              :model-value="Boolean(shiftOf(day))"
              @update:model-value="open => toggleDay(day, open)"
            />
            <span class="break-words">{{ dayName(day) }}</span>
          </label>
          <div
            v-if="shiftOf(day)"
            class="flex flex-wrap items-center w-full min-w-0 gap-x-3 gap-y-1 sm:w-auto sm:flex-1"
          >
            <div
              class="grid items-center w-full max-w-64 gap-2 grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]"
            >
              <input
                type="time"
                data-testid="ai-agent-schedule-start"
                :aria-label="
                  t('CRM_AI_AGENTS.SCHEDULE.START', { day: dayName(day) })
                "
                :value="shiftOf(day).start"
                class="!px-2 !mb-0"
                :class="fieldClass"
                @change="event => setTime(day, 'start', event.target.value)"
              />
              <span class="text-sm text-n-slate-11" aria-hidden="true">-</span>
              <input
                type="time"
                data-testid="ai-agent-schedule-end"
                :aria-label="
                  t('CRM_AI_AGENTS.SCHEDULE.END', { day: dayName(day) })
                "
                :value="shiftOf(day).end"
                class="!px-2 !mb-0"
                :class="fieldClass"
                @change="event => setTime(day, 'end', event.target.value)"
              />
            </div>
            <span
              v-if="note(shiftOf(day))"
              data-testid="ai-agent-schedule-note"
              class="text-xs break-words text-n-slate-11"
            >
              {{ note(shiftOf(day)) }}
            </span>
          </div>
          <span v-else class="text-sm text-n-slate-11">
            {{ t('CRM_AI_AGENTS.SCHEDULE.CLOSED') }}
          </span>
        </li>
      </ul>
      <p
        v-if="!openDays"
        role="alert"
        data-testid="ai-agent-schedule-empty"
        class="mb-0 text-sm text-n-ruby-11"
      >
        {{ t('CRM_AI_AGENTS.SCHEDULE.NO_DAY') }}
      </p>
      <button
        v-if="hasDifferentHours"
        type="button"
        data-testid="ai-agent-schedule-same"
        class="self-start p-0 text-sm text-start break-words bg-transparent border-0 text-n-brand hover:underline"
        @click="sameHours"
      >
        {{
          t('CRM_AI_AGENTS.SCHEDULE.SAME_HOURS', {
            hours: `${firstShift.start} - ${firstShift.end}`,
          })
        }}
      </button>
      <p
        v-if="timeZone"
        data-testid="ai-agent-schedule-zone"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.SCHEDULE.TIME_ZONE', { zone: timeZone }) }}
      </p>

      <label
        data-testid="ai-agent-holidays"
        class="flex items-center gap-3 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          class="shrink-0"
          :model-value="form.closed_on_holidays"
          @update:model-value="checked => (form.closed_on_holidays = checked)"
        />
        {{ t('CRM_AI_AGENTS.SCHEDULE.HOLIDAYS') }}
      </label>

      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.SCHEDULE.MESSAGE') }}
        <textarea
          v-model="form.out_of_hours_message"
          data-testid="ai-agent-out-of-hours-message"
          rows="2"
          class="!mb-0"
          :maxlength="LIMITS.OUT_OF_HOURS_MESSAGE"
          :placeholder="t('CRM_AI_AGENTS.SCHEDULE.MESSAGE_PLACEHOLDER')"
          :class="fieldClass"
        />
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.SCHEDULE.MESSAGE_HELP') }}
        </span>
      </label>
    </template>
  </section>
</template>
