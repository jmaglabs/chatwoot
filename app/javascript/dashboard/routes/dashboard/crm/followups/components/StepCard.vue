<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { STEP_ICONS } from '../helpers/constants';
import { canMoveStep } from '../helpers/stepTree';

// One step of the flow: what it does in plain words, its problems (after a
// save) and the buttons to move, copy or delete it. Clicking opens the editor.
const props = defineProps({
  step: { type: Object, required: true },
});

const { t } = useI18n();
const builder = inject('followupBuilder');

const isSelected = computed(() => builder.selectedId.value === props.step.id);
const problems = computed(() => builder.errors.value[props.step.id] || []);
const summary = computed(() => builder.describe(props.step));
const typeLabel = computed(() =>
  t(`CRM_FOLLOWUPS.STEP_TYPES.${props.step.type}`)
);
const canMoveUp = computed(() =>
  canMoveStep(builder.steps.value, props.step.id, -1)
);
const canMoveDown = computed(() =>
  canMoveStep(builder.steps.value, props.step.id, 1)
);

const cardClass = computed(() => {
  if (isSelected.value) return 'border-n-brand ring-1 ring-n-brand';
  if (problems.value.length) return 'border-n-ruby-8';
  return 'border-n-weak';
});
</script>

<template>
  <article
    class="flex flex-col w-72 border rounded-xl bg-n-solid-1"
    :class="cardClass"
    :data-step-id="step.id"
  >
    <button
      type="button"
      class="flex items-start w-full gap-3 p-3 rounded-t-xl text-start hover:bg-n-alpha-1"
      :aria-label="t('CRM_FOLLOWUPS.BUILDER.EDIT_STEP', { type: typeLabel })"
      :aria-pressed="isSelected"
      data-test="step-card"
      @click="builder.select(step.id)"
    >
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-alpha-2 text-n-slate-12"
      >
        <Icon
          :icon="STEP_ICONS[step.type] || 'i-lucide-circle'"
          class="size-4"
        />
      </span>
      <span class="flex flex-col min-w-0 gap-0.5">
        <span class="text-sm font-medium text-n-slate-12">
          {{ typeLabel }}
        </span>
        <span
          v-if="summary"
          class="text-xs break-words text-n-slate-11 line-clamp-2"
        >
          {{ summary }}
        </span>
        <span v-else class="text-xs text-n-amber-11">
          {{ t('CRM_FOLLOWUPS.BUILDER.INCOMPLETE') }}
        </span>
      </span>
    </button>
    <ul
      v-if="problems.length"
      role="alert"
      class="flex flex-col gap-1 px-3 pb-2 m-0 text-xs list-none text-n-ruby-11"
    >
      <li v-for="problem in problems" :key="problem">{{ problem }}</li>
    </ul>
    <div
      v-if="!builder.isReadOnly.value"
      class="flex justify-end gap-0.5 px-2 pb-2"
    >
      <Button
        icon="i-lucide-arrow-up"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :disabled="!canMoveUp"
        :aria-label="t('CRM_FOLLOWUPS.BUILDER.MOVE_UP')"
        :title="t('CRM_FOLLOWUPS.BUILDER.MOVE_UP')"
        @click="builder.move(step.id, -1)"
      />
      <Button
        icon="i-lucide-arrow-down"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :disabled="!canMoveDown"
        :aria-label="t('CRM_FOLLOWUPS.BUILDER.MOVE_DOWN')"
        :title="t('CRM_FOLLOWUPS.BUILDER.MOVE_DOWN')"
        @click="builder.move(step.id, 1)"
      />
      <Button
        icon="i-lucide-copy"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :aria-label="t('CRM_FOLLOWUPS.BUILDER.DUPLICATE_STEP')"
        :title="t('CRM_FOLLOWUPS.BUILDER.DUPLICATE_STEP')"
        data-test="step-duplicate"
        @click="builder.duplicate(step.id)"
      />
      <Button
        icon="i-lucide-trash-2"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :aria-label="t('CRM_FOLLOWUPS.BUILDER.DELETE_STEP')"
        :title="t('CRM_FOLLOWUPS.BUILDER.DELETE_STEP')"
        data-test="step-delete"
        @click="builder.remove(step.id)"
      />
    </div>
  </article>
</template>
