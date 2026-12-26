<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import AiAuditCriterionForm from './AiAuditCriterionForm.vue';
import { AUDIT_LIMITS } from '../audit';

// Critérios: what the AI checks in each conversation and call of the day.
// The administrator writes them; with none yet, ready examples can be added
// and then edited. Up to 15. Deleting one keeps the past reviews.
const props = defineProps({
  criteria: { type: Array, default: () => [] },
});
const emit = defineEmits(['changed']);

const { t } = useI18n();

const editing = ref(null);
const adding = ref(false);
const isSaving = ref(false);
const confirming = ref(null);

// A criterion being written, which only its own button saves.
const isWriting = computed(() => adding.value || editing.value !== null);
defineExpose({ isWriting });

const isFull = computed(() => props.criteria.length >= AUDIT_LIMITS.CRITERIA);
const scaleLabel = scale =>
  scale === 'yes_no'
    ? t('CRM_AI_AUDIT.CRITERIA.SCALE_YES_NO')
    : t('CRM_AI_AUDIT.CRITERIA.SCALE_SCORE');

const EXAMPLES = [
  { key: 'GREETING', weight: 1, scale: 'yes_no' },
  { key: 'ANSWER', weight: 3, scale: 'score' },
  { key: 'TONE', weight: 2, scale: 'score' },
  { key: 'NEXT_STEP', weight: 2, scale: 'yes_no' },
  { key: 'RIGHT_INFO', weight: 3, scale: 'score' },
];
const exampleText = key =>
  ({
    GREETING: [
      t('CRM_AI_AUDIT.EXAMPLES.GREETING.NAME'),
      t('CRM_AI_AUDIT.EXAMPLES.GREETING.DESCRIPTION'),
    ],
    ANSWER: [
      t('CRM_AI_AUDIT.EXAMPLES.ANSWER.NAME'),
      t('CRM_AI_AUDIT.EXAMPLES.ANSWER.DESCRIPTION'),
    ],
    TONE: [
      t('CRM_AI_AUDIT.EXAMPLES.TONE.NAME'),
      t('CRM_AI_AUDIT.EXAMPLES.TONE.DESCRIPTION'),
    ],
    NEXT_STEP: [
      t('CRM_AI_AUDIT.EXAMPLES.NEXT_STEP.NAME'),
      t('CRM_AI_AUDIT.EXAMPLES.NEXT_STEP.DESCRIPTION'),
    ],
    RIGHT_INFO: [
      t('CRM_AI_AUDIT.EXAMPLES.RIGHT_INFO.NAME'),
      t('CRM_AI_AUDIT.EXAMPLES.RIGHT_INFO.DESCRIPTION'),
    ],
  })[key];

const run = async (work, success) => {
  isSaving.value = true;
  try {
    await work();
    if (success) useAlert(success);
    return true;
  } catch (error) {
    useAlert(
      error?.response?.data?.message || t('CRM_AI_AUDIT.CRITERIA.SAVE_ERROR')
    );
    return false;
  } finally {
    isSaving.value = false;
    emit('changed');
  }
};

const create = async params => {
  if (await run(() => CrmAiAuditAPI.createCriterion(params))) {
    adding.value = false;
  }
};
const update = async (criterion, params) => {
  if (await run(() => CrmAiAuditAPI.updateCriterion(criterion.id, params))) {
    editing.value = null;
  }
};
const remove = async criterion => {
  confirming.value = null;
  await run(
    () => CrmAiAuditAPI.deleteCriterion(criterion.id),
    t('CRM_AI_AUDIT.CRITERIA.DELETED')
  );
};
const addExamples = () =>
  run(async () => {
    // One by one: the API keeps the order they were added in.
    // eslint-disable-next-line no-restricted-syntax
    for (const example of EXAMPLES) {
      const [name, description] = exampleText(example.key);
      // eslint-disable-next-line no-await-in-loop
      await CrmAiAuditAPI.createCriterion({
        name,
        description,
        weight: example.weight,
        scale: example.scale,
        active: true,
      });
    }
  }, t('CRM_AI_AUDIT.CRITERIA.EXAMPLES_ADDED'));
</script>

<template>
  <section class="flex flex-col min-w-0 gap-3" data-testid="audit-criteria">
    <div class="flex flex-wrap items-start gap-3">
      <div class="flex flex-col min-w-0 gap-1 basis-full sm:basis-0 sm:flex-1">
        <h2 class="mb-0 text-base font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AUDIT.CRITERIA.TITLE') }}
        </h2>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CRM_AI_AUDIT.CRITERIA.HELP', { max: AUDIT_LIMITS.CRITERIA }) }}
        </p>
      </div>
      <Button
        v-if="!adding && !isFull"
        data-testid="audit-criterion-add"
        :label="t('CRM_AI_AUDIT.CRITERIA.ADD')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="adding = true"
      />
    </div>

    <div
      v-if="!criteria.length && !adding"
      class="flex flex-col items-start gap-2 p-4 rounded-xl bg-n-alpha-1"
      data-testid="audit-criteria-empty"
    >
      <p class="mb-0 text-sm break-words text-n-slate-12">
        {{ t('CRM_AI_AUDIT.CRITERIA.EMPTY') }}
      </p>
      <Button
        data-testid="audit-criteria-examples"
        :label="t('CRM_AI_AUDIT.CRITERIA.USE_EXAMPLES')"
        icon="i-lucide-sparkles"
        variant="faded"
        size="sm"
        type="button"
        :is-loading="isSaving"
        :disabled="isSaving"
        @click="addExamples"
      />
    </div>

    <ul
      v-if="criteria.length"
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="criterion in criteria"
        :key="criterion.id"
        data-testid="audit-criterion"
        class="flex flex-col min-w-0 gap-2 px-4 py-3"
      >
        <AiAuditCriterionForm
          v-if="editing === criterion.id"
          :criterion="criterion"
          :is-saving="isSaving"
          @save="params => update(criterion, params)"
          @cancel="editing = null"
        />
        <template v-else>
          <div class="flex flex-wrap items-start gap-x-3 gap-y-2">
            <div
              class="flex flex-col min-w-0 gap-0.5 basis-full sm:basis-0 sm:flex-1"
            >
              <span
                class="text-sm font-medium break-words text-n-slate-12"
                :class="{ 'opacity-60': !criterion.active }"
                >{{ criterion.name }}</span
              >
              <span
                v-if="criterion.description"
                class="text-xs break-words text-n-slate-11"
                >{{ criterion.description }}</span
              >
              <span class="text-xs text-n-slate-11">
                {{
                  t('CRM_AI_AUDIT.CRITERIA.META', {
                    weight: criterion.weight,
                    scale: scaleLabel(criterion.scale),
                  })
                }}
                <template v-if="!criterion.active">
                  · {{ t('CRM_AI_AUDIT.CRITERIA.PAUSED') }}
                </template>
              </span>
            </div>
            <div class="flex flex-wrap gap-2 shrink-0">
              <template v-if="confirming === criterion.id">
                <Button
                  data-testid="audit-criterion-delete-confirm"
                  :label="t('CRM_AI_AUDIT.CRITERIA.DELETE_CONFIRM')"
                  color="ruby"
                  size="sm"
                  type="button"
                  :disabled="isSaving"
                  @click="remove(criterion)"
                />
                <Button
                  :label="t('CRM_AI_AUDIT.CANCEL')"
                  variant="faded"
                  color="slate"
                  size="sm"
                  type="button"
                  @click="confirming = null"
                />
              </template>
              <template v-else>
                <Button
                  data-testid="audit-criterion-edit"
                  :label="t('CRM_AI_AUDIT.CRITERIA.EDIT')"
                  icon="i-lucide-pencil"
                  variant="faded"
                  color="slate"
                  size="sm"
                  type="button"
                  @click="editing = criterion.id"
                />
                <Button
                  data-testid="audit-criterion-delete"
                  :label="t('CRM_AI_AUDIT.CRITERIA.DELETE')"
                  icon="i-lucide-trash-2"
                  variant="faded"
                  color="ruby"
                  size="sm"
                  type="button"
                  @click="confirming = criterion.id"
                />
              </template>
            </div>
          </div>
          <p
            v-if="confirming === criterion.id"
            role="alert"
            class="mb-0 text-xs break-words text-n-ruby-11"
          >
            {{ t('CRM_AI_AUDIT.CRITERIA.DELETE_HINT') }}
          </p>
        </template>
      </li>
    </ul>

    <div
      v-if="adding"
      class="p-4 border rounded-xl border-n-weak"
      data-testid="audit-criterion-new"
    >
      <AiAuditCriterionForm
        :is-saving="isSaving"
        @save="create"
        @cancel="adding = false"
      />
    </div>
    <p
      v-if="isFull"
      data-testid="audit-criteria-full"
      class="mb-0 text-xs text-n-slate-11"
    >
      {{ t('CRM_AI_AUDIT.CRITERIA.FULL', { max: AUDIT_LIMITS.CRITERIA }) }}
    </p>
  </section>
</template>
