<script setup>
import { computed, reactive, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { AUDIT_LIMITS, FIELD_CLASS, SCALES, WEIGHTS } from '../audit';

// One criterion of the audit: what the AI checks, how much it weighs and
// how it is rated (0 to 10, or yes/no). Used to add and to edit.
const props = defineProps({
  criterion: { type: Object, default: null },
  isSaving: { type: Boolean, default: false },
});
const emit = defineEmits(['save', 'cancel']);

const { t } = useI18n();

const form = reactive({});
const reset = () =>
  Object.assign(form, {
    name: props.criterion?.name || '',
    description: props.criterion?.description || '',
    weight: props.criterion?.weight || 1,
    scale: props.criterion?.scale || 'score',
    active: props.criterion ? Boolean(props.criterion.active) : true,
  });
watch(() => props.criterion, reset, { immediate: true });

const valid = computed(
  () =>
    form.name.trim().length > 0 &&
    form.name.length <= AUDIT_LIMITS.NAME &&
    form.description.length <= AUDIT_LIMITS.DESCRIPTION
);
const scaleLabel = scale =>
  scale === 'yes_no'
    ? t('CRM_AI_AUDIT.CRITERIA.SCALE_YES_NO')
    : t('CRM_AI_AUDIT.CRITERIA.SCALE_SCORE');

const submit = () => {
  if (!valid.value || props.isSaving) return;
  emit('save', {
    name: form.name.trim(),
    description: form.description.trim(),
    weight: Number(form.weight),
    scale: form.scale,
    active: form.active,
  });
};
</script>

<template>
  <form
    class="flex flex-col min-w-0 gap-3"
    data-testid="audit-criterion-form"
    @submit.prevent="submit"
  >
    <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
      {{ t('CRM_AI_AUDIT.CRITERIA.NAME') }}
      <input
        v-model="form.name"
        type="text"
        data-testid="audit-criterion-name"
        :maxlength="AUDIT_LIMITS.NAME"
        :placeholder="t('CRM_AI_AUDIT.CRITERIA.NAME_PLACEHOLDER')"
        :class="FIELD_CLASS"
      />
    </label>
    <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
      {{ t('CRM_AI_AUDIT.CRITERIA.DESCRIPTION') }}
      <textarea
        v-model="form.description"
        rows="2"
        data-testid="audit-criterion-description"
        :maxlength="AUDIT_LIMITS.DESCRIPTION"
        :placeholder="t('CRM_AI_AUDIT.CRITERIA.DESCRIPTION_PLACEHOLDER')"
        :class="FIELD_CLASS"
      />
      <span class="text-xs text-end text-n-slate-11 tabular-nums">
        {{ form.description.length }}/{{ AUDIT_LIMITS.DESCRIPTION }}
      </span>
    </label>
    <div class="grid grid-cols-1 gap-3 sm:grid-cols-3 sm:items-end">
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.CRITERIA.WEIGHT') }}
        <select
          v-model.number="form.weight"
          data-testid="audit-criterion-weight"
          :class="FIELD_CLASS"
          class="h-9 !py-0"
        >
          <option v-for="weight in WEIGHTS" :key="weight" :value="weight">
            {{ weight }}
          </option>
        </select>
      </label>
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.CRITERIA.SCALE') }}
        <select
          v-model="form.scale"
          data-testid="audit-criterion-scale"
          :class="FIELD_CLASS"
          class="h-9 !py-0"
        >
          <option v-for="scale in SCALES" :key="scale" :value="scale">
            {{ scaleLabel(scale) }}
          </option>
        </select>
      </label>
      <label
        class="flex items-center h-9 gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          v-model="form.active"
          class="shrink-0"
          data-testid="audit-criterion-active"
        />
        <span class="break-words">{{ t('CRM_AI_AUDIT.CRITERIA.ACTIVE') }}</span>
      </label>
    </div>
    <div class="flex flex-wrap justify-end gap-2">
      <Button
        :label="t('CRM_AI_AUDIT.CANCEL')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="emit('cancel')"
      />
      <Button
        data-testid="audit-criterion-save"
        :label="t('CRM_AI_AUDIT.CRITERIA.SAVE')"
        size="sm"
        type="submit"
        :disabled="!valid || isSaving"
        :is-loading="isSaving"
      />
    </div>
  </form>
</template>
