<script setup>
import { computed, inject, reactive, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import {
  ACTION_KINDS,
  CLASSIFY_MODES,
  CONDITION_RULES,
  CONVERSATION_STATUSES,
  LIMITS,
  MESSAGE_VARIABLES,
  WAIT_UNITS,
} from '../helpers/constants';
import { addCategory, removeCategory, stepExits } from '../helpers/stepGraph';

// Form of the selected step, shown beside the board or in the side panel. Every
// change goes straight to the flow on screen; nothing is saved until "Save".
const { t } = useI18n();
const builder = inject('followupBuilder');

const step = computed(() => builder.selectedStep.value);
const problems = computed(() =>
  step.value ? builder.errors.value[step.value.id] || [] : []
);
const placeholder = computed(() => t('CRM_FOLLOWUPS.SELECT_PLACEHOLDER'));

const set = changes => builder.update(step.value.id, changes);

// Keeps the place and the exits; drops the fields of the old choice.
const reset = fields => {
  const { id, type, position } = step.value;
  const exits = Object.fromEntries(
    stepExits(step.value).map(({ key, target }) => [key, target])
  );
  builder.replace({ id, type, position, ...exits, ...fields });
};

const toInteger = value => {
  const number = parseInt(value, 10);
  return Number.isNaN(number) ? '' : number;
};

const options = (values, prefix) =>
  values.map(value => ({ value, label: t(`${prefix}.${value}`) }));

const unitOptions = computed(() => options(WAIT_UNITS, 'CRM_FOLLOWUPS.UNITS'));
const ruleOptions = computed(() =>
  options(CONDITION_RULES, 'CRM_FOLLOWUPS.RULES')
);
const statusOptions = computed(() =>
  options(CONVERSATION_STATUSES, 'CRM_FOLLOWUPS.CONVERSATION_STATUSES')
);
const kindOptions = computed(() =>
  options(ACTION_KINDS, 'CRM_FOLLOWUPS.ACTION_KINDS')
);
const modeOptions = computed(() =>
  options(CLASSIFY_MODES, 'CRM_FOLLOWUPS.CLASSIFY_MODES')
);

// Mode "ai" reads the reply with the account AI; while it is off or out of
// budget the keywords decide, so the editor says so.
const AI_BLOCKED_REASONS = [
  'disabled',
  'no_budget',
  'over_budget',
  'provider_missing',
];
const isAiMode = computed(() => step.value?.mode === 'ai');
const aiWarning = computed(() => {
  const reason = builder.lookups.aiBlockedReason?.value;
  if (!isAiMode.value || !reason) return '';
  const key = AI_BLOCKED_REASONS.includes(reason) ? reason : 'other';
  return t(`CRM_FOLLOWUPS.EDITOR.AI_BLOCKED.${key.toUpperCase()}`);
});

const funnelOptions = computed(() =>
  builder.lookups.funnels.value.map(funnel => ({
    value: funnel.id,
    label: funnel.name,
  }))
);
const stageOptions = computed(() => {
  const funnel = builder.lookups.funnels.value.find(
    item => String(item.id) === String(step.value?.funnel_id)
  );
  return (funnel?.stages || []).map(stage => ({
    value: stage.id,
    label: stage.name,
  }));
});
const labelOptions = computed(() =>
  builder.lookups.labels.value.map(label => ({
    value: label.title,
    label: label.title,
  }))
);
const agentOptions = computed(() =>
  builder.lookups.agents.value.map(agent => ({
    value: agent.id,
    label: agent.name,
  }))
);
const teamOptions = computed(() =>
  builder.lookups.teams.value.map(team => ({
    value: team.id,
    label: team.name,
  }))
);
const assignTargetOptions = computed(() => [
  { value: 'user', label: t('CRM_FOLLOWUPS.EDITOR.ASSIGN_USER') },
  { value: 'team', label: t('CRM_FOLLOWUPS.EDITOR.ASSIGN_TEAM') },
]);
const repeatOptions = computed(() =>
  step.value ? builder.repeatOptions(step.value.id) : []
);
const exits = computed(() => (step.value ? stepExits(step.value) : []));
const exitOptions = computed(() =>
  step.value ? builder.exitOptions(step.value.id) : []
);

// "user" or "team" for the assign action (kept while nobody is chosen yet).
const assignTarget = reactive({});
const assignTargetOf = current => {
  if (current.user_id) return 'user';
  if (current.team_id) return 'team';
  return assignTarget[current.id] || '';
};
const setAssignTarget = value => {
  assignTarget[step.value.id] = value;
  reset({ kind: 'assign' });
};

const onFunnel = value => set({ funnel_id: value, stage_id: '' });

const addVariable = name => {
  const content = step.value.content || '';
  const spacer = content && !/\s$/.test(content) ? ' ' : '';
  set({ content: `${content}${spacer}{{${name}}}` });
};

// Keywords are typed as text ("sim, quero, pode ser"); the text stays as typed
// while the list is updated.
const keywordDrafts = reactive({});
watch(
  () => step.value?.id,
  () => {
    Object.keys(keywordDrafts).forEach(key => delete keywordDrafts[key]);
  }
);
const keywordText = category =>
  keywordDrafts[category.key] ?? (category.keywords || []).join(', ');
const parseKeywords = text =>
  text
    .split(/[,\n]/)
    .map(word => word.trim())
    .filter(Boolean);

const categories = computed(() => step.value?.categories || []);

const updateCategory = (key, changes) => {
  set({
    categories: categories.value.map(category =>
      category.key === key ? { ...category, ...changes } : category
    ),
  });
};
const onKeywords = (key, text) => {
  keywordDrafts[key] = text;
  updateCategory(key, { keywords: parseKeywords(text) });
};
const onAddCategory = () => builder.replace(addCategory(step.value));
const onRemoveCategory = key =>
  builder.replace(removeCategory(step.value, key));

const setWaitUpTo = changes =>
  set({ wait_up_to: { ...(step.value.wait_up_to || {}), ...changes } });
</script>

<template>
  <div class="flex flex-col gap-5" data-test="step-editor">
    <template v-if="step">
      <ul
        v-if="problems.length"
        role="alert"
        class="flex flex-col gap-1 p-3 m-0 text-sm list-none border rounded-lg border-n-ruby-8 text-n-ruby-11"
      >
        <li v-for="problem in problems" :key="problem">{{ problem }}</li>
      </ul>

      <template v-if="step.type === 'wait'">
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.EDITOR.WAIT_HINT') }}
        </p>
        <div class="grid grid-cols-2 gap-3">
          <Input
            :model-value="step.amount"
            type="number"
            min="1"
            :max="String(LIMITS.WAIT_AMOUNT_MAX)"
            :label="t('CRM_FOLLOWUPS.EDITOR.AMOUNT')"
            data-field="amount"
            @update:model-value="value => set({ amount: toInteger(value) })"
          />
          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.UNIT') }}
            </span>
            <Select
              :model-value="step.unit || ''"
              class="!w-full [&>select]:w-full"
              data-field="unit"
              :options="unitOptions"
              :placeholder="placeholder"
              @update:model-value="value => set({ unit: value })"
            />
          </label>
        </div>
      </template>

      <template v-else-if="step.type === 'send_message'">
        <TextArea
          :model-value="step.content || ''"
          :label="t('CRM_FOLLOWUPS.EDITOR.MESSAGE')"
          :placeholder="t('CRM_FOLLOWUPS.EDITOR.MESSAGE_PLACEHOLDER')"
          :max-length="LIMITS.CONTENT_MAX"
          show-character-count
          auto-height
          min-height="8rem"
          data-field="content"
          @update:model-value="value => set({ content: value })"
        />
        <div class="flex flex-col gap-2">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.VARIABLES') }}
          </span>
          <div class="flex flex-wrap gap-2">
            <Button
              v-for="variable in MESSAGE_VARIABLES"
              :key="variable"
              :label="
                t(`CRM_FOLLOWUPS.VARIABLES.${variable.replace('.', '_')}`)
              "
              size="xs"
              color="slate"
              variant="faded"
              type="button"
              @click="addVariable(variable)"
            />
          </div>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CRM_FOLLOWUPS.EDITOR.MESSAGE_HINT') }}
          </p>
        </div>
      </template>

      <template v-else-if="step.type === 'condition'">
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.EDITOR.CONDITION_HINT') }}
        </p>
        <label class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.RULE') }}
          </span>
          <Select
            :model-value="step.rule || ''"
            class="!w-full [&>select]:w-full"
            data-field="rule"
            :options="ruleOptions"
            :placeholder="placeholder"
            @update:model-value="value => reset({ rule: value })"
          />
        </label>
        <label v-if="step.rule === 'has_label'" class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.LABEL') }}
          </span>
          <Select
            :model-value="step.label || ''"
            class="!w-full [&>select]:w-full"
            data-field="label"
            :options="labelOptions"
            :placeholder="placeholder"
            @update:model-value="value => set({ label: value })"
          />
        </label>
        <label
          v-if="step.rule === 'conversation_status'"
          class="flex flex-col gap-1"
        >
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.STATUS') }}
          </span>
          <Select
            :model-value="step.status || ''"
            class="!w-full [&>select]:w-full"
            data-field="status"
            :options="statusOptions"
            :placeholder="placeholder"
            @update:model-value="value => set({ status: value })"
          />
        </label>
      </template>

      <template v-else-if="step.type === 'classify_reply'">
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.EDITOR.CLASSIFY_HINT') }}
        </p>
        <label class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.MODE') }}
          </span>
          <Select
            :model-value="step.mode || ''"
            class="!w-full [&>select]:w-full"
            data-field="mode"
            :options="modeOptions"
            :placeholder="placeholder"
            @update:model-value="value => set({ mode: value })"
          />
          <span v-if="isAiMode" class="text-sm text-n-slate-11">
            {{ t('CRM_FOLLOWUPS.EDITOR.MODE_AI_HINT') }}
          </span>
          <span
            v-if="aiWarning"
            class="text-sm text-n-amber-11"
            data-test="ai-blocked"
          >
            {{ aiWarning }}
          </span>
        </label>
        <div class="grid grid-cols-2 gap-3">
          <Input
            :model-value="step.wait_up_to?.amount ?? ''"
            type="number"
            min="1"
            :max="String(LIMITS.WAIT_AMOUNT_MAX)"
            :label="t('CRM_FOLLOWUPS.EDITOR.WAIT_UP_TO')"
            data-field="wait-up-to-amount"
            @update:model-value="
              value => setWaitUpTo({ amount: toInteger(value) })
            "
          />
          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.UNIT') }}
            </span>
            <Select
              :model-value="step.wait_up_to?.unit || ''"
              class="!w-full [&>select]:w-full"
              data-field="wait-up-to-unit"
              :options="unitOptions"
              :placeholder="placeholder"
              @update:model-value="value => setWaitUpTo({ unit: value })"
            />
          </label>
        </div>
        <fieldset class="flex flex-col gap-3 p-0 m-0 border-0">
          <legend class="mb-1 text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.CATEGORIES') }}
          </legend>
          <p class="mb-0 text-sm text-n-slate-11">
            {{
              isAiMode
                ? t('CRM_FOLLOWUPS.EDITOR.CATEGORIES_HINT_AI')
                : t('CRM_FOLLOWUPS.EDITOR.CATEGORIES_HINT')
            }}
          </p>
          <div
            v-for="category in categories"
            :key="category.key"
            class="flex flex-col gap-3 p-3 border rounded-lg border-n-weak"
            data-test="category"
          >
            <div class="flex items-end gap-2">
              <Input
                class="flex-1"
                :model-value="category.label || ''"
                :label="t('CRM_FOLLOWUPS.EDITOR.CATEGORY_NAME')"
                :placeholder="t('CRM_FOLLOWUPS.EDITOR.CATEGORY_PLACEHOLDER')"
                :maxlength="LIMITS.CATEGORY_LABEL_MAX"
                @update:model-value="
                  value => updateCategory(category.key, { label: value })
                "
              />
              <Button
                icon="i-lucide-trash-2"
                size="sm"
                color="slate"
                variant="ghost"
                type="button"
                :aria-label="t('CRM_FOLLOWUPS.EDITOR.REMOVE_CATEGORY')"
                :title="t('CRM_FOLLOWUPS.EDITOR.REMOVE_CATEGORY')"
                @click="onRemoveCategory(category.key)"
              />
            </div>
            <Input
              :model-value="keywordText(category)"
              :label="
                isAiMode
                  ? t('CRM_FOLLOWUPS.EDITOR.KEYWORDS_AI')
                  : t('CRM_FOLLOWUPS.EDITOR.KEYWORDS')
              "
              :placeholder="t('CRM_FOLLOWUPS.EDITOR.KEYWORDS_PLACEHOLDER')"
              @update:model-value="value => onKeywords(category.key, value)"
            />
          </div>
          <div>
            <Button
              :label="t('CRM_FOLLOWUPS.EDITOR.ADD_CATEGORY')"
              icon="i-lucide-plus"
              size="sm"
              color="slate"
              variant="faded"
              type="button"
              :disabled="categories.length >= LIMITS.MAX_CATEGORIES"
              data-test="add-category"
              @click="onAddCategory"
            />
          </div>
        </fieldset>
      </template>

      <template v-else-if="step.type === 'action'">
        <label class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.ACTION') }}
          </span>
          <Select
            :model-value="step.kind || ''"
            class="!w-full [&>select]:w-full"
            data-field="kind"
            :options="kindOptions"
            :placeholder="placeholder"
            @update:model-value="value => reset({ kind: value })"
          />
        </label>
        <label v-if="step.kind === 'add_label'" class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.LABEL') }}
          </span>
          <Select
            :model-value="step.label || ''"
            class="!w-full [&>select]:w-full"
            data-field="label"
            :options="labelOptions"
            :placeholder="placeholder"
            @update:model-value="value => set({ label: value })"
          />
        </label>
        <template v-if="step.kind === 'assign'">
          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.ASSIGN_TO') }}
            </span>
            <Select
              :model-value="assignTargetOf(step)"
              class="!w-full [&>select]:w-full"
              data-field="assign-target"
              :options="assignTargetOptions"
              :placeholder="placeholder"
              @update:model-value="setAssignTarget"
            />
          </label>
          <label
            v-if="assignTargetOf(step) === 'user'"
            class="flex flex-col gap-1"
          >
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.ASSIGN_USER') }}
            </span>
            <Select
              :model-value="step.user_id || ''"
              class="!w-full [&>select]:w-full"
              data-field="user"
              :options="agentOptions"
              :placeholder="placeholder"
              @update:model-value="value => set({ user_id: value })"
            />
          </label>
          <label
            v-if="assignTargetOf(step) === 'team'"
            class="flex flex-col gap-1"
          >
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.ASSIGN_TEAM') }}
            </span>
            <Select
              :model-value="step.team_id || ''"
              class="!w-full [&>select]:w-full"
              data-field="team"
              :options="teamOptions"
              :placeholder="placeholder"
              @update:model-value="value => set({ team_id: value })"
            />
          </label>
        </template>
        <template v-if="step.kind === 'handoff_alert'">
          <Input
            :model-value="step.title || ''"
            :label="t('CRM_FOLLOWUPS.EDITOR.ALERT_TITLE')"
            :placeholder="t('CRM_FOLLOWUPS.EDITOR.ALERT_TITLE_PLACEHOLDER')"
            :maxlength="LIMITS.ALERT_TITLE_MAX"
            data-field="title"
            @update:model-value="value => set({ title: value })"
          />
          <p class="mb-0 text-sm text-n-slate-11" data-test="alert-hint">
            {{ t('CRM_FOLLOWUPS.EDITOR.ALERT_HINT') }}
          </p>
        </template>
      </template>

      <template v-else-if="step.type === 'repeat'">
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.EDITOR.REPEAT_HINT') }}
        </p>
        <label class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_FOLLOWUPS.EDITOR.REPEAT_TARGET') }}
          </span>
          <Select
            :model-value="step.target_step_id || ''"
            class="!w-full [&>select]:w-full"
            data-field="target"
            :options="repeatOptions"
            :placeholder="
              repeatOptions.length
                ? placeholder
                : t('CRM_FOLLOWUPS.EDITOR.REPEAT_NO_TARGETS')
            "
            @update:model-value="value => set({ target_step_id: value })"
          />
        </label>
        <Input
          :model-value="step.max_times ?? ''"
          type="number"
          :min="String(LIMITS.REPEAT_MIN)"
          :max="String(LIMITS.REPEAT_MAX)"
          :label="t('CRM_FOLLOWUPS.EDITOR.REPEAT_TIMES')"
          :message="
            t('CRM_FOLLOWUPS.EDITOR.REPEAT_TIMES_HINT', {
              min: LIMITS.REPEAT_MIN,
              max: LIMITS.REPEAT_MAX,
            })
          "
          data-field="max-times"
          @update:model-value="value => set({ max_times: toInteger(value) })"
        />
      </template>

      <p v-else-if="step.type === 'end'" class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_FOLLOWUPS.EDITOR.END_HINT') }}
      </p>

      <template
        v-if="
          (step.type === 'condition' && step.rule === 'in_stage') ||
          (step.type === 'action' && step.kind === 'move_stage')
        "
      >
        <div class="grid grid-cols-2 gap-3">
          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.FUNNEL') }}
            </span>
            <Select
              :model-value="step.funnel_id || ''"
              class="!w-full [&>select]:w-full"
              data-field="funnel"
              :options="funnelOptions"
              :placeholder="placeholder"
              @update:model-value="onFunnel"
            />
          </label>
          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FOLLOWUPS.EDITOR.STAGE') }}
            </span>
            <Select
              :model-value="step.stage_id || ''"
              class="!w-full [&>select]:w-full"
              data-field="stage"
              :options="stageOptions"
              :placeholder="placeholder"
              :disabled="!step.funnel_id"
              @update:model-value="value => set({ stage_id: value })"
            />
          </label>
        </div>
      </template>

      <fieldset
        v-if="exits.length"
        class="flex flex-col gap-3 p-0 pt-4 m-0 border-0 border-t border-n-weak"
      >
        <legend class="sr-only">
          {{ t('CRM_FOLLOWUPS.EDITOR.EXITS') }}
        </legend>
        <label
          v-for="exit in exits"
          :key="exit.key"
          class="flex flex-col gap-1"
        >
          <span class="text-sm font-medium break-words text-n-slate-12">
            {{ builder.exitLabel(step, exit.key) }}
          </span>
          <Select
            :model-value="exit.target"
            class="!w-full [&>select]:w-full"
            :options="exitOptions"
            :data-field="`exit-${exit.key}`"
            @update:model-value="
              value => builder.connect(step.id, exit.key, value)
            "
          />
        </label>
      </fieldset>
    </template>
  </div>
</template>
