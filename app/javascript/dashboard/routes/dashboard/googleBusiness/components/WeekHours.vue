<script setup>
// The opening hours of the week: [{ day: 'monday', opens, closes }], with more
// than one row for a day that closes for lunch.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import HoursInputs from './HoursInputs.vue';
import { DAYS, DEFAULT_HOURS } from '../details';

const rows = defineModel({ type: Array, required: true });

const { t } = useI18n();

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const days = computed(() =>
  DAYS.map((day, index) => ({
    day,
    name: t(`GOOGLE_BUSINESS.DETAILS.HOURS.DAYS.${index}`),
    openings: rows.value.filter(row => row.day === day),
  }))
);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */

const add = (day, hours) => {
  rows.value = [...rows.value, { day, ...hours }];
};
const remove = row => {
  rows.value = rows.value.filter(other => other !== row);
};
const replace = (row, changed) => {
  rows.value = rows.value.map(other => (other === row ? changed : other));
};
const toggle = (day, opens) => {
  const [model] = rows.value;
  if (opens)
    add(
      day,
      model ? { opens: model.opens, closes: model.closes } : DEFAULT_HOURS
    );
  else rows.value = rows.value.filter(row => row.day !== day);
};
</script>

<template>
  <ul
    class="flex flex-col p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
  >
    <li
      v-for="{ day, name, openings } in days"
      :key="day"
      class="flex flex-wrap items-start px-3 py-2 gap-x-3 gap-y-2"
      data-testid="week-day"
    >
      <label
        class="flex items-center gap-3 mb-0 text-sm cursor-pointer min-h-9 w-32 shrink-0 text-n-slate-12"
      >
        <Checkbox
          class="shrink-0"
          :model-value="openings.length > 0"
          @update:model-value="toggle(day, $event)"
        />
        {{ name }}
      </label>
      <div
        v-if="openings.length"
        class="flex flex-col w-full min-w-0 gap-2 sm:w-auto sm:flex-1"
      >
        <div
          v-for="(row, index) in openings"
          :key="index"
          class="flex items-center min-w-0 gap-1"
        >
          <HoursInputs
            :day="name"
            :model-value="row"
            @update:model-value="replace(row, $event)"
          />
          <Button
            v-if="openings.length > 1"
            type="button"
            size="sm"
            variant="ghost"
            color="slate"
            icon="i-lucide-x"
            :aria-label="
              t('GOOGLE_BUSINESS.DETAILS.HOURS.REMOVE', { day: name })
            "
            data-testid="remove-hours"
            @click="remove(row)"
          />
        </div>
        <Button
          type="button"
          size="xs"
          variant="link"
          icon="i-lucide-plus"
          class="self-start"
          :label="t('GOOGLE_BUSINESS.DETAILS.HOURS.ADD')"
          :aria-label="t('GOOGLE_BUSINESS.DETAILS.HOURS.ADD_TO', { day: name })"
          data-testid="add-hours"
          @click="add(day, { opens: '', closes: '' })"
        />
      </div>
      <span v-else class="flex items-center text-sm min-h-9 text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.DETAILS.HOURS.CLOSED') }}
      </span>
    </li>
  </ul>
</template>
