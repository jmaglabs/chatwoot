<script setup>
// The days of the week and the times of an automatic story.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { weekdayNames } from '../calendar';

defineProps({
  timezoneName: { type: String, required: true },
});
const weekdays = defineModel('weekdays', { type: Array, required: true });
const times = defineModel('times', { type: Array, required: true });

const MAX_TIMES = 24;

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const days = computed(() => {
  const long = weekdayNames(resolvedLocale.value, 'long');
  return weekdayNames(resolvedLocale.value, 'short').map((short, day) => ({
    day,
    short,
    long: long[day],
  }));
});
const toggle = day => {
  weekdays.value = weekdays.value.includes(day)
    ? weekdays.value.filter(chosen => chosen !== day)
    : [...weekdays.value, day].sort();
};

const change = (index, time) => {
  times.value = times.value.map((old, at) => (at === index ? time : old));
};
const remove = index => {
  times.value = times.value.filter((_, at) => at !== index);
};
</script>

<template>
  <fieldset class="flex flex-wrap gap-2 p-0 m-0 border-0">
    <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
      {{ t('SOCIAL_STORIES.RULE_FORM.DAYS') }}
    </legend>
    <Button
      v-for="{ day, short, long } in days"
      :key="day"
      type="button"
      size="sm"
      :variant="weekdays.includes(day) ? 'solid' : 'faded'"
      :color="weekdays.includes(day) ? 'blue' : 'slate'"
      :label="short"
      :aria-label="long"
      :aria-pressed="weekdays.includes(day)"
      data-testid="weekday"
      @click="toggle(day)"
    />
  </fieldset>

  <fieldset class="flex flex-col gap-3 p-0 m-0 border-0">
    <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
      {{ t('SOCIAL_STORIES.RULE_FORM.TIMES') }}
    </legend>
    <ul class="flex flex-wrap gap-3 p-0 m-0 list-none">
      <li
        v-for="(time, index) in times"
        :key="index"
        class="flex items-center gap-1"
      >
        <Input
          type="time"
          class="w-32"
          :model-value="time"
          :aria-label="
            t('SOCIAL_STORIES.RULE_FORM.TIME', { position: index + 1 })
          "
          required
          data-testid="rule-time"
          @update:model-value="change(index, $event)"
        />
        <Button
          v-if="times.length > 1"
          type="button"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-x"
          :aria-label="
            t('SOCIAL_STORIES.RULE_FORM.REMOVE_TIME', { position: index + 1 })
          "
          data-testid="remove-time"
          @click="remove(index)"
        />
      </li>
    </ul>
    <Button
      v-if="times.length < MAX_TIMES"
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      icon="i-lucide-plus"
      class="self-start"
      :label="t('SOCIAL_STORIES.RULE_FORM.ADD_TIME')"
      data-testid="add-time"
      @click="times = [...times, '']"
    />
    <p class="mb-0 text-xs text-n-slate-11">{{ timezoneName }}</p>
  </fieldset>
</template>
