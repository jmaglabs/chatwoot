<script setup>
// Holidays and other days out of the week: [{ date, closed, opens, closes }].
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import HoursInputs from './HoursInputs.vue';
import { DEFAULT_HOURS } from '../details';

const rows = defineModel({ type: Array, required: true });

const { t } = useI18n();

const change = (index, values) => {
  rows.value = rows.value.map((row, position) =>
    position === index ? { ...row, ...values } : row
  );
};
const add = () => {
  rows.value = [
    ...rows.value,
    { date: '', closed: true, opens: null, closes: null },
  ];
};
const remove = index => {
  rows.value = rows.value.filter((_, position) => position !== index);
};
const setClosed = (index, closed) =>
  change(
    index,
    closed
      ? { closed, opens: null, closes: null }
      : { closed, ...DEFAULT_HOURS }
  );
</script>

<template>
  <div class="flex flex-col items-start gap-3">
    <ul
      v-if="rows.length"
      class="flex flex-col w-full p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="(row, index) in rows"
        :key="index"
        class="flex items-start min-w-0 gap-2 px-3 py-2"
        data-testid="special-day"
      >
        <div class="flex flex-wrap items-center flex-1 min-w-0 gap-x-4 gap-y-2">
          <Input
            type="date"
            size="sm"
            class="w-40 max-w-full dark:[color-scheme:dark]"
            required
            :model-value="row.date"
            :aria-label="t('GOOGLE_BUSINESS.DETAILS.SPECIAL_HOURS.DATE')"
            data-testid="special-date"
            @update:model-value="change(index, { date: $event })"
          />
          <label
            class="flex items-center gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              :model-value="row.closed"
              @update:model-value="setClosed(index, $event)"
            />
            {{ t('GOOGLE_BUSINESS.DETAILS.HOURS.CLOSED') }}
          </label>
          <HoursInputs
            v-if="!row.closed"
            :day="row.date"
            :model-value="row"
            @update:model-value="change(index, $event)"
          />
        </div>
        <Button
          type="button"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-x"
          :aria-label="
            t('GOOGLE_BUSINESS.DETAILS.SPECIAL_HOURS.REMOVE', {
              date: row.date,
            })
          "
          data-testid="remove-special-day"
          @click="remove(index)"
        />
      </li>
    </ul>
    <Button
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      icon="i-lucide-plus"
      :label="t('GOOGLE_BUSINESS.DETAILS.SPECIAL_HOURS.ADD')"
      data-testid="add-special-day"
      @click="add"
    />
  </div>
</template>
