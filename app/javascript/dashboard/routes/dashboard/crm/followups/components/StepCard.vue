<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { STEP_ICONS } from '../helpers/constants';

// One step on the list: number, what it does in plain words, where it goes,
// its problems and the buttons to copy or delete it. Clicking opens the form.
const props = defineProps({
  step: { type: Object, required: true },
  isSelected: { type: Boolean, default: false },
});
const emit = defineEmits(['edit']);

const { t } = useI18n();
const builder = inject('followupBuilder');

const view = computed(() => builder.viewOf(props.step));

const cardClass = computed(() => {
  if (props.isSelected) return 'border-n-brand ring-1 ring-n-brand';
  if (view.value.problems.length) return 'border-n-ruby-8';
  return 'border-n-weak';
});
</script>

<template>
  <article
    class="flex flex-col w-full border rounded-xl bg-n-solid-1"
    :class="cardClass"
    :data-step-id="step.id"
  >
    <button
      type="button"
      class="flex items-start w-full gap-3 p-3 rounded-t-xl text-start hover:bg-n-alpha-1"
      :aria-label="t('CRM_FOLLOWUPS.BUILDER.EDIT_STEP', { type: view.title })"
      :aria-pressed="isSelected"
      data-test="step-card"
      @click="emit('edit')"
    >
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-alpha-2 text-n-slate-12"
      >
        <Icon
          :icon="STEP_ICONS[step.type] || 'i-lucide-circle'"
          class="size-4"
        />
      </span>
      <span class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span
          class="flex flex-wrap items-center gap-2 text-sm font-medium text-n-slate-12"
        >
          {{ view.title }}
          <span
            v-if="view.isStart"
            class="px-2 py-0.5 text-xs font-normal rounded-full bg-n-teal-3 text-n-teal-11"
          >
            {{ t('CRM_FOLLOWUPS.BUILDER.START_HERE') }}
          </span>
        </span>
        <span
          v-if="view.summary"
          class="text-xs break-words text-n-slate-11 line-clamp-2"
        >
          {{ view.summary }}
        </span>
        <span
          v-for="warning in view.warnings"
          :key="warning"
          class="text-xs text-n-amber-11"
          data-test="step-warning"
        >
          {{ warning }}
        </span>
      </span>
    </button>
    <ul
      v-if="view.exits.length"
      class="flex flex-col gap-1 px-3 pb-2 m-0 text-xs list-none text-n-slate-11"
    >
      <li
        v-for="exit in view.exits"
        :key="exit.key"
        class="flex flex-wrap items-center min-w-0 gap-1"
        data-test="step-exit"
      >
        <span class="min-w-0 break-words">{{ exit.label }}</span>
        <Icon
          icon="i-lucide-arrow-right"
          class="flex-shrink-0 size-3 rtl:rotate-180"
        />
        <span
          class="min-w-0 break-words"
          :class="exit.target ? 'text-n-slate-12' : 'text-n-slate-10'"
        >
          {{ exit.title }}
        </span>
      </li>
    </ul>
    <ul
      v-if="view.problems.length"
      role="alert"
      class="flex flex-col gap-1 px-3 pb-2 m-0 text-xs list-none text-n-ruby-11"
    >
      <li v-for="problem in view.problems" :key="problem">{{ problem }}</li>
    </ul>
    <div
      v-if="!builder.isReadOnly.value"
      class="flex flex-wrap justify-end gap-0.5 px-2 pb-2"
    >
      <Button
        v-if="!view.isStart"
        :label="t('CRM_FOLLOWUPS.BUILDER.SET_START')"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        data-test="set-start"
        @click="builder.setStart(step.id)"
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
