<script setup>
import { computed, inject, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ExitSelect from './ExitSelect.vue';
import MessageExtras from './MessageExtras.vue';
import {
  ACTION_MODULES,
  ACTION_TYPES,
  ANSWER_TYPES,
  DEFAULT_ATTEMPTS,
  DEFAULT_TIMEOUT_MINUTES,
  LIMITS,
  MESSAGE_VARIABLES,
  OPERATORS_WITHOUT_VALUE,
  RULE_OPERATORS,
  RULE_TYPES,
  WAIT_UNITS,
} from '../helpers/constants';
import {
  MINUTE_UNITS,
  answersForField,
  attributeTypes,
  splitMinutes,
  toInteger,
} from '../helpers/flow';

// Form of the selected block, in the side panel. Every change goes straight
// to the flow on screen; nothing is saved until "Save".
const { t } = useI18n();
const editor = inject('chatbotEditor');

const block = computed(() => editor.selectedBlock.value);
const problems = computed(() =>
  block.value ? editor.errors.value[block.value.id] || [] : []
);
const set = changes => editor.update(block.value.id, changes);

const options = (values, prefix) =>
  values.map(value => ({ value, label: t(`${prefix}.${value}`) }));
const none = computed(() => ({ value: '', label: t('CRM_CHATBOTS.NONE') }));
const choose = t('CRM_CHATBOTS.CHOOSE');
const emptyExit = t('CRM_CHATBOTS.EXITS.EMPTY');

const hasText = computed(() =>
  ['message', 'menu', 'question'].includes(block.value?.type)
);
const hasFarewell = computed(() =>
  ['ai', 'team', 'end'].includes(block.value?.type)
);
const hasRetries = computed(() =>
  ['menu', 'question'].includes(block.value?.type)
);

const variableLabel = name => `{{${name}}}`;
const addVariable = name =>
  set({ text: `${block.value.text || ''}${variableLabel(name)}` });

// --- lists ---
const types = computed(() => attributeTypes(editor.lookups.attributes.value));
const labelOptions = computed(() =>
  editor.lookups.labels.value.map(label => ({
    value: label.title,
    label: label.title,
  }))
);
const teamOptions = computed(() => [
  none.value,
  ...editor.lookups.teams.value.map(team => ({
    value: team.id,
    label: team.name,
  })),
]);
const agentOptions = computed(() => [
  none.value,
  ...editor.lookups.agents.value.map(agent => ({
    value: agent.id,
    label: agent.name,
  })),
]);
const chatbotOptions = computed(() =>
  editor.lookups.chatbots.value.map(chatbot => ({
    value: chatbot.id,
    label: chatbot.name,
  }))
);
const funnelOptions = computed(() =>
  editor.lookups.funnels.value.map(funnel => ({
    value: funnel.id,
    label: funnel.name,
  }))
);
const stageOptions = funnelId => {
  const funnel = editor.lookups.funnels.value.find(
    item => String(item.id) === String(funnelId)
  );
  return (funnel?.stages || []).map(stage => ({
    value: stage.id,
    label: stage.name,
  }));
};
const answerOptions = computed(() =>
  options(ANSWER_TYPES, 'CRM_CHATBOTS.ANSWER_TYPES')
);
// Only the fields that keep this kind of answer.
const saveToOptions = computed(() => [
  { value: '', label: t('CRM_CHATBOTS.FORM.SAVE_TO_NONE') },
  ...editor.fieldOptions.value.filter(field =>
    (answersForField(field.value, types.value) || []).includes(
      block.value.answer_type
    )
  ),
]);
const unitOptions = computed(() => options(WAIT_UNITS, 'CRM_CHATBOTS.UNITS'));
const minuteUnitOptions = computed(() =>
  options(Object.keys(MINUTE_UNITS), 'CRM_CHATBOTS.UNITS')
);
const matchOptions = computed(() =>
  options(['all', 'any'], 'CRM_CHATBOTS.FORM.MATCH')
);
const ruleTypeOptions = computed(() =>
  options(RULE_TYPES, 'CRM_CHATBOTS.RULE_TYPES')
);
const operatorOptions = type =>
  options(RULE_OPERATORS[type] || [], 'CRM_CHATBOTS.OPERATORS');
// An action of a module that is off is hidden, unless the block already uses it.
const actionTypeOptions = computed(() => {
  const used = (block.value.actions || []).map(action => action.type);
  return options(
    ACTION_TYPES.filter(type => {
      const lookup = ACTION_MODULES[type];
      return !lookup || editor.lookups[lookup].value || used.includes(type);
    }),
    'CRM_CHATBOTS.ACTION_TYPES'
  );
});
const actionTeamOptions = computed(() => teamOptions.value.slice(1));
// Only follow-ups that are on, and the one already chosen.
const followupOptions = chosen =>
  editor.lookups.followups.value
    .filter(item => item.active || String(item.id) === String(chosen))
    .map(item => ({ value: item.id, label: item.name }));

// --- menu options ---
const setOption = (index, changes) => {
  const list = [...(block.value.options || [])];
  list[index] = { ...list[index], ...changes };
  set({ options: list });
};
const addOption = () =>
  set({ options: [...(block.value.options || []), { title: '', next: '' }] });
const removeOption = index =>
  set({ options: block.value.options.filter((_, item) => item !== index) });

// --- time to answer, typed as amount and unit ---
const timeoutUnit = ref('hours');
watch(
  () => block.value?.id,
  () => {
    timeoutUnit.value = splitMinutes(block.value?.timeout_minutes).unit;
  },
  { immediate: true }
);
const timeoutAmount = computed(
  () => splitMinutes(block.value?.timeout_minutes).amount
);
const setTimeoutValue = (amount, unit) => {
  timeoutUnit.value = unit;
  const number = toInteger(amount);
  set({ timeout_minutes: number ? number * MINUTE_UNITS[unit] : null });
};
const timeoutPlaceholder = computed(() =>
  String(DEFAULT_TIMEOUT_MINUTES / MINUTE_UNITS[timeoutUnit.value])
);

// --- conditions ---
const RULE_DEFAULTS = {
  label: { type: 'label', operator: 'has', label: '' },
  field: { type: 'field', operator: 'filled', field: '' },
  business_hours: { type: 'business_hours', operator: 'open' },
  instagram_follow: { type: 'instagram_follow', operator: 'follows' },
};
const setRule = (index, rule) => {
  const list = [...(block.value.rules || [])];
  list[index] = rule;
  set({ rules: list });
};
const addRule = () =>
  set({ rules: [...(block.value.rules || []), { ...RULE_DEFAULTS.label }] });
const removeRule = index =>
  set({ rules: block.value.rules.filter((_, item) => item !== index) });

// --- actions ---
const ACTION_DEFAULTS = {
  add_label: { type: 'add_label', label: '' },
  remove_label: { type: 'remove_label', label: '' },
  set_field: { type: 'set_field', field: '', value: '' },
  move_stage: { type: 'move_stage', funnel_id: null, stage_id: null },
  set_team: { type: 'set_team', team_id: null },
  start_followup: { type: 'start_followup', followup_id: null },
};
const setAction = (index, action) => {
  const list = [...(block.value.actions || [])];
  list[index] = action;
  set({ actions: list });
};
const addAction = () =>
  set({
    actions: [...(block.value.actions || []), { ...ACTION_DEFAULTS.add_label }],
  });
const removeAction = index =>
  set({ actions: block.value.actions.filter((_, item) => item !== index) });

const optional = value => (value === '' ? null : value);
</script>

<template>
  <div v-if="block" class="flex flex-col gap-4" data-test="block-editor">
    <ul
      v-if="problems.length"
      role="alert"
      class="flex flex-col gap-1 p-3 m-0 text-sm list-none border rounded-lg border-n-ruby-8 text-n-ruby-11"
    >
      <li v-for="problem in problems" :key="problem">{{ problem }}</li>
    </ul>

    <!-- Text the customer reads -->
    <div v-if="hasText || hasFarewell" class="flex flex-col gap-2">
      <TextArea
        :model-value="block.text || ''"
        :label="
          hasFarewell
            ? t('CRM_CHATBOTS.FORM.FAREWELL')
            : t('CRM_CHATBOTS.FORM.TEXT')
        "
        :max-length="LIMITS.TEXT_MAX"
        auto-height
        min-height="5rem"
        data-test="block-text"
        @update:model-value="set({ text: $event })"
      />
      <div class="flex flex-wrap items-center gap-1 text-xs text-n-slate-11">
        {{ t('CRM_CHATBOTS.FORM.VARIABLES') }}
        <button
          v-for="name in MESSAGE_VARIABLES"
          :key="name"
          type="button"
          class="px-1.5 py-0.5 rounded bg-n-alpha-2 hover:bg-n-alpha-3 text-n-slate-12"
          @click="addVariable(name)"
        >
          {{ variableLabel(name) }}
        </button>
      </div>
    </div>

    <MessageExtras v-if="block.type === 'message'" />

    <!-- Menu -->
    <template v-if="block.type === 'menu'">
      <div class="flex flex-col gap-3">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_CHATBOTS.FORM.OPTIONS') }}
        </span>
        <div
          v-for="(option, index) in block.options || []"
          :key="index"
          class="flex flex-col gap-2 p-3 border rounded-lg border-n-weak"
          data-test="menu-option"
        >
          <div class="flex items-center gap-2">
            <Input
              :model-value="option.title"
              :placeholder="
                t('CRM_CHATBOTS.EXITS.OPTION', { number: index + 1 })
              "
              :maxlength="LIMITS.OPTION_MAX"
              class="flex-1"
              @update:model-value="setOption(index, { title: $event })"
            />
            <Button
              icon="i-lucide-x"
              size="sm"
              color="slate"
              variant="ghost"
              type="button"
              :disabled="block.options.length <= 1"
              :aria-label="t('CRM_CHATBOTS.REMOVE')"
              :title="t('CRM_CHATBOTS.REMOVE')"
              @click="removeOption(index)"
            />
          </div>
          <ExitSelect
            :model-value="option.next"
            :label="t('CRM_CHATBOTS.FORM.GOES_TO')"
            :block-id="block.id"
            :empty-label="emptyExit"
            @update:model-value="setOption(index, { next: $event })"
          />
        </div>
        <Button
          v-if="(block.options || []).length < LIMITS.OPTIONS_MAX"
          :label="t('CRM_CHATBOTS.FORM.ADD_OPTION')"
          icon="i-lucide-plus"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          class="self-start"
          data-test="add-option"
          @click="addOption"
        />
      </div>
    </template>

    <!-- Question -->
    <template v-if="block.type === 'question'">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.ANSWER_TYPE') }}
        <Select
          :model-value="block.answer_type || 'text'"
          :options="answerOptions"
          @update:model-value="set({ answer_type: $event, save_to: '' })"
        />
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.SAVE_TO') }}
        <Select
          :model-value="block.save_to || ''"
          :options="saveToOptions"
          class="max-w-full"
          data-test="save-to"
          @update:model-value="set({ save_to: $event })"
        />
      </label>
      <ExitSelect
        :model-value="block.next"
        :label="t('CRM_CHATBOTS.EXITS.next')"
        :block-id="block.id"
        :empty-label="emptyExit"
        @update:model-value="set({ next: $event })"
      />
    </template>

    <!-- What happens when the customer does not understand or does not answer -->
    <template v-if="hasRetries">
      <TextArea
        :model-value="block.error_text || ''"
        :label="t('CRM_CHATBOTS.FORM.ERROR_TEXT')"
        :placeholder="t('CRM_CHATBOTS.FORM.ERROR_TEXT_PLACEHOLDER')"
        :max-length="LIMITS.ERROR_TEXT_MAX"
        auto-height
        min-height="3rem"
        @update:model-value="set({ error_text: $event })"
      />
      <Input
        :model-value="block.max_attempts ?? ''"
        type="number"
        min="1"
        :max="String(LIMITS.ATTEMPTS_MAX)"
        :label="t('CRM_CHATBOTS.FORM.ATTEMPTS')"
        :placeholder="String(DEFAULT_ATTEMPTS)"
        @update:model-value="set({ max_attempts: toInteger($event) })"
      />
      <ExitSelect
        :model-value="block.failed_next"
        :label="t('CRM_CHATBOTS.EXITS.failed_next')"
        :block-id="block.id"
        :empty-label="emptyExit"
        @update:model-value="set({ failed_next: $event })"
      />
      <div class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.TIMEOUT') }}
        <div class="flex items-center gap-2">
          <Input
            :model-value="timeoutAmount"
            type="number"
            min="1"
            :placeholder="timeoutPlaceholder"
            :aria-label="t('CRM_CHATBOTS.FORM.TIMEOUT')"
            class="w-24"
            data-test="timeout-amount"
            @update:model-value="setTimeoutValue($event, timeoutUnit)"
          />
          <Select
            :model-value="timeoutUnit"
            :options="minuteUnitOptions"
            :aria-label="t('CRM_CHATBOTS.FORM.UNIT')"
            @update:model-value="setTimeoutValue(timeoutAmount, $event)"
          />
        </div>
      </div>
      <ExitSelect
        :model-value="block.timeout_next"
        :label="t('CRM_CHATBOTS.EXITS.timeout_next')"
        :block-id="block.id"
        :empty-label="t('CRM_CHATBOTS.EXITS.EMPTY_TIMEOUT')"
        @update:model-value="set({ timeout_next: $event })"
      />
    </template>

    <!-- Condition -->
    <template v-if="block.type === 'condition'">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.MATCH_LABEL') }}
        <Select
          :model-value="block.match || 'all'"
          :options="matchOptions"
          @update:model-value="set({ match: $event })"
        />
      </label>
      <div
        v-for="(rule, index) in block.rules || []"
        :key="index"
        class="flex flex-wrap items-start gap-2 p-3 border rounded-lg border-n-weak"
        data-test="condition-rule"
      >
        <Select
          :model-value="rule.type"
          :options="ruleTypeOptions"
          :aria-label="t('CRM_CHATBOTS.FORM.RULE')"
          @update:model-value="setRule(index, { ...RULE_DEFAULTS[$event] })"
        />
        <Select
          v-if="rule.type === 'label'"
          :model-value="rule.label || ''"
          :options="labelOptions"
          :placeholder="choose"
          :aria-label="t('CRM_CHATBOTS.FORM.LABEL')"
          @update:model-value="setRule(index, { ...rule, label: $event })"
        />
        <Select
          v-if="rule.type === 'field'"
          :model-value="rule.field || ''"
          :options="editor.fieldOptions.value"
          :placeholder="choose"
          :aria-label="t('CRM_CHATBOTS.FORM.FIELD')"
          @update:model-value="setRule(index, { ...rule, field: $event })"
        />
        <Select
          :model-value="rule.operator"
          :options="operatorOptions(rule.type)"
          :aria-label="t('CRM_CHATBOTS.FORM.OPERATOR')"
          @update:model-value="setRule(index, { ...rule, operator: $event })"
        />
        <Input
          v-if="
            rule.type === 'field' &&
            !OPERATORS_WITHOUT_VALUE.includes(rule.operator)
          "
          :model-value="rule.value ?? ''"
          :placeholder="t('CRM_CHATBOTS.FORM.VALUE')"
          :maxlength="LIMITS.VALUE_MAX"
          class="flex-1 min-w-[8rem]"
          @update:model-value="setRule(index, { ...rule, value: $event })"
        />
        <Button
          icon="i-lucide-x"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :disabled="block.rules.length <= 1"
          :aria-label="t('CRM_CHATBOTS.REMOVE')"
          :title="t('CRM_CHATBOTS.REMOVE')"
          @click="removeRule(index)"
        />
        <p
          v-if="rule.type === 'instagram_follow'"
          class="w-full mb-0 text-xs text-n-slate-11"
        >
          {{ t('CRM_CHATBOTS.FORM.INSTAGRAM_FOLLOW_HELP') }}
        </p>
      </div>
      <Button
        v-if="(block.rules || []).length < LIMITS.RULES_MAX"
        :label="t('CRM_CHATBOTS.FORM.ADD_RULE')"
        icon="i-lucide-plus"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        class="self-start"
        @click="addRule"
      />
      <ExitSelect
        :model-value="block.next"
        :label="t('CRM_CHATBOTS.EXITS.yes')"
        :block-id="block.id"
        :empty-label="emptyExit"
        @update:model-value="set({ next: $event })"
      />
      <ExitSelect
        :model-value="block.else_next"
        :label="t('CRM_CHATBOTS.EXITS.else_next')"
        :block-id="block.id"
        :empty-label="emptyExit"
        @update:model-value="set({ else_next: $event })"
      />
    </template>

    <!-- Actions -->
    <template v-if="block.type === 'action'">
      <div
        v-for="(action, index) in block.actions || []"
        :key="index"
        class="flex flex-wrap items-start gap-2 p-3 border rounded-lg border-n-weak"
        data-test="block-action"
      >
        <Select
          :model-value="action.type"
          :options="actionTypeOptions"
          :aria-label="t('CRM_CHATBOTS.FORM.ACTION')"
          @update:model-value="setAction(index, { ...ACTION_DEFAULTS[$event] })"
        />
        <Select
          v-if="['add_label', 'remove_label'].includes(action.type)"
          :model-value="action.label || ''"
          :options="labelOptions"
          :placeholder="choose"
          :aria-label="t('CRM_CHATBOTS.FORM.LABEL')"
          @update:model-value="setAction(index, { ...action, label: $event })"
        />
        <template v-if="action.type === 'set_field'">
          <Select
            :model-value="action.field || ''"
            :options="editor.fieldOptions.value"
            :placeholder="choose"
            :aria-label="t('CRM_CHATBOTS.FORM.FIELD')"
            @update:model-value="setAction(index, { ...action, field: $event })"
          />
          <Input
            :model-value="action.value ?? ''"
            :placeholder="t('CRM_CHATBOTS.FORM.VALUE')"
            :maxlength="LIMITS.VALUE_MAX"
            class="flex-1 min-w-[8rem]"
            @update:model-value="setAction(index, { ...action, value: $event })"
          />
        </template>
        <template v-if="action.type === 'move_stage'">
          <Select
            :model-value="action.funnel_id ?? ''"
            :options="funnelOptions"
            :placeholder="choose"
            :aria-label="t('CRM_CHATBOTS.FORM.FUNNEL')"
            @update:model-value="
              setAction(index, { ...action, funnel_id: $event, stage_id: null })
            "
          />
          <Select
            :model-value="action.stage_id ?? ''"
            :options="stageOptions(action.funnel_id)"
            :placeholder="choose"
            :aria-label="t('CRM_CHATBOTS.FORM.STAGE')"
            @update:model-value="
              setAction(index, { ...action, stage_id: $event })
            "
          />
        </template>
        <Select
          v-if="action.type === 'set_team'"
          :model-value="action.team_id ?? ''"
          :options="actionTeamOptions"
          :placeholder="choose"
          :aria-label="t('CRM_CHATBOTS.FORM.TEAM')"
          @update:model-value="setAction(index, { ...action, team_id: $event })"
        />
        <Select
          v-if="action.type === 'start_followup'"
          :model-value="action.followup_id ?? ''"
          :options="followupOptions(action.followup_id)"
          :placeholder="choose"
          :aria-label="t('CRM_CHATBOTS.FORM.FOLLOWUP')"
          @update:model-value="
            setAction(index, { ...action, followup_id: $event })
          "
        />
        <Button
          icon="i-lucide-x"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :disabled="block.actions.length <= 1"
          :aria-label="t('CRM_CHATBOTS.REMOVE')"
          :title="t('CRM_CHATBOTS.REMOVE')"
          @click="removeAction(index)"
        />
      </div>
      <Button
        v-if="(block.actions || []).length < LIMITS.ACTIONS_MAX"
        :label="t('CRM_CHATBOTS.FORM.ADD_ACTION')"
        icon="i-lucide-plus"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        class="self-start"
        @click="addAction"
      />
    </template>

    <!-- Wait -->
    <template v-if="block.type === 'wait'">
      <div class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.WAIT') }}
        <div class="flex items-center gap-2">
          <Input
            :model-value="block.amount ?? ''"
            type="number"
            min="1"
            :aria-label="t('CRM_CHATBOTS.FORM.WAIT')"
            class="w-24"
            data-test="wait-amount"
            @update:model-value="set({ amount: toInteger($event) })"
          />
          <Select
            :model-value="block.unit || 'hours'"
            :options="unitOptions"
            :aria-label="t('CRM_CHATBOTS.FORM.UNIT')"
            @update:model-value="set({ unit: $event })"
          />
        </div>
      </div>
    </template>

    <!-- Exit after a message, an action or a wait -->
    <ExitSelect
      v-if="['message', 'action', 'wait'].includes(block.type)"
      :model-value="block.next"
      :label="t('CRM_CHATBOTS.EXITS.next')"
      :block-id="block.id"
      :empty-label="emptyExit"
      @update:model-value="set({ next: $event })"
    />
    <ExitSelect
      v-if="block.type === 'wait'"
      :model-value="block.reply_next"
      :label="t('CRM_CHATBOTS.EXITS.reply_next')"
      :block-id="block.id"
      :empty-label="emptyExit"
      @update:model-value="set({ reply_next: $event })"
    />

    <!-- Another chatbot -->
    <label
      v-if="block.type === 'chatbot'"
      class="flex flex-col gap-1 text-sm text-n-slate-12"
    >
      {{ t('CRM_CHATBOTS.FORM.CHATBOT') }}
      <Select
        :model-value="block.chatbot_id ?? ''"
        :options="chatbotOptions"
        :placeholder="choose"
        class="max-w-full"
        @update:model-value="set({ chatbot_id: optional($event) })"
      />
    </label>

    <!-- Team -->
    <template v-if="block.type === 'team'">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.TEAM') }}
        <Select
          :model-value="block.team_id ?? ''"
          :options="teamOptions"
          class="max-w-full"
          @update:model-value="set({ team_id: optional($event) })"
        />
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.AGENT') }}
        <Select
          :model-value="block.user_id ?? ''"
          :options="agentOptions"
          class="max-w-full"
          @update:model-value="set({ user_id: optional($event) })"
        />
      </label>
    </template>
  </div>
</template>
