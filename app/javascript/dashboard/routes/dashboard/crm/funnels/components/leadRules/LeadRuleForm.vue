<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  ANY_LEAD_SOURCE,
  LEAD_CONDITIONS,
  NO_VALUE,
} from '../../helpers/constants';
import { assignableAgents, leadSourceInboxes } from '../../helpers/leadSources';
import { useLeadRuleText } from '../../composables/useLeadRuleText';

// Form of a lead rule: the condition, then what to do with the lead (card in
// a funnel stage, assignee, conversation in an inbox). It only collects the
// choices and emits them; the page saves them.
const props = defineProps({
  rule: { type: Object, default: null },
  funnels: { type: Array, default: () => [] },
  inboxes: { type: Array, default: () => [] },
  agents: { type: Array, default: () => [] },
  labels: { type: Array, default: () => [] },
  leadSources: { type: Array, default: () => [] },
  whatsappFlows: { type: Array, default: () => [] },
  // New rule opened from a lead source ("Criar regra para esta fonte").
  presetLeadSourceId: { type: Number, default: null },
  isSaving: { type: Boolean, default: false },
  error: { type: String, default: '' },
});

const emit = defineEmits(['submit', 'cancel']);

const { t } = useI18n();
const { conditionLabel, conditionHint } = useLeadRuleText();

const NAME_MAX = 120;
const KEYWORD_MAX = 255;

const initialLeadSource = () => {
  if (props.rule?.any_lead_source) return ANY_LEAD_SOURCE;
  if (props.rule) return props.rule.lead_source_id ?? '';
  return props.presetLeadSourceId ?? '';
};

const form = reactive({
  name: props.rule?.name || '',
  conditionType:
    props.rule?.condition_type ||
    (props.presetLeadSourceId ? 'lead_source' : ''),
  inboxId: props.rule?.inbox_id ?? '',
  labelId: props.rule?.label_id ?? '',
  leadSourceId: initialLeadSource(),
  whatsappFlowId: props.rule?.whatsapp_flow_id ?? '',
  keyword: props.rule?.keyword || '',
  funnelId: props.rule?.funnel_id ?? NO_VALUE,
  stageId: props.rule?.stage_id ?? NO_VALUE,
  targetInboxId: props.rule?.target_inbox_id ?? NO_VALUE,
  assigneeId: props.rule?.assignee_id ?? NO_VALUE,
  active: props.rule ? !!props.rule.active : true,
});

const submitted = ref(false);

const conditionOptions = computed(() =>
  LEAD_CONDITIONS.map(value => ({ value, label: conditionLabel(value) }))
);

const toOptions = (items, labelKey = 'name') =>
  items.map(item => ({ value: item.id, label: item[labelKey] }));

// WhatsApp Flows show the inbox too: two numbers can have Flows with the same name.
const flowOptions = computed(() =>
  props.whatsappFlows.map(flow => ({
    value: flow.id,
    label: flow.inbox_name ? `${flow.name} (${flow.inbox_name})` : flow.name,
  }))
);

// The inbox, label, lead source or WhatsApp Flow that the chosen condition needs.
const target = computed(
  () =>
    ({
      inbox: {
        field: 'inboxId',
        label: t('CRM_LEADS.FORM.INBOX_LABEL'),
        options: toOptions(props.inboxes),
      },
      label: {
        field: 'labelId',
        label: t('CRM_LEADS.FORM.LABEL_LABEL'),
        options: toOptions(props.labels, 'title'),
      },
      lead_source: {
        field: 'leadSourceId',
        label: t('CRM_LEADS.FORM.LEAD_SOURCE_LABEL'),
        options: [
          {
            value: ANY_LEAD_SOURCE,
            label: t('CRM_LEADS.FORM.ANY_LEAD_SOURCE'),
          },
          ...toOptions(props.leadSources),
        ],
      },
      whatsapp_flow: {
        field: 'whatsappFlowId',
        label: t('CRM_LEADS.FORM.WHATSAPP_FLOW_LABEL'),
        options: flowOptions.value,
      },
    })[form.conditionType] || null
);

const funnel = computed(
  () => props.funnels.find(item => item.id === Number(form.funnelId)) || null
);

const funnelOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_LEADS.FORM.NO_FUNNEL') },
  ...toOptions(props.funnels),
]);

// New cards go to open stages; a won or lost stage chosen before stays listed.
const stageOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_LEADS.FORM.FIRST_STAGE') },
  ...toOptions(
    (funnel.value?.stages || []).filter(
      stage => stage.kind === 'open' || stage.id === props.rule?.stage_id
    )
  ),
]);

// Inboxes where a conversation can be opened without a first message. One
// chosen before stays listed.
const targetInboxOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_LEADS.FORM.NO_TARGET_INBOX') },
  ...toOptions(
    props.inboxes.filter(
      inbox =>
        leadSourceInboxes([inbox]).length ||
        inbox.id === props.rule?.target_inbox_id
    )
  ),
]);

const assigneeOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_LEADS.FORM.ROUND_ROBIN') },
  ...assignableAgents(props.agents, funnel.value).map(agent => ({
    value: agent.id,
    label: agent.available_name || agent.name,
  })),
]);

const funnelHint = computed(() =>
  form.conditionType === 'lead_source'
    ? t('CRM_LEADS.FORM.FUNNEL_HINT_LEAD_SOURCE')
    : t('CRM_LEADS.FORM.FUNNEL_HINT')
);

watch(
  () => form.funnelId,
  () => {
    form.stageId = NO_VALUE;
    const stillAllowed = assigneeOptions.value.some(
      option => option.value === Number(form.assigneeId)
    );
    if (!stillAllowed) form.assigneeId = NO_VALUE;
  }
);

const nameError = computed(() =>
  submitted.value && !form.name.trim() ? t('CRM_LEADS.FORM.NAME_REQUIRED') : ''
);
const conditionError = computed(() =>
  submitted.value && !form.conditionType
    ? t('CRM_LEADS.FORM.CONDITION_REQUIRED')
    : ''
);
const targetError = computed(() =>
  submitted.value && target.value && !form[target.value.field]
    ? t('CRM_LEADS.FORM.TARGET_REQUIRED')
    : ''
);
const keywordError = computed(() =>
  submitted.value &&
  form.conditionType === 'first_message' &&
  !form.keyword.trim()
    ? t('CRM_LEADS.FORM.KEYWORD_REQUIRED')
    : ''
);

const chosenId = value =>
  value === '' || value === NO_VALUE ? null : Number(value);

const anySource = computed(
  () =>
    form.conditionType === 'lead_source' &&
    form.leadSourceId === ANY_LEAD_SOURCE
);

const onSubmit = () => {
  submitted.value = true;
  if (
    nameError.value ||
    conditionError.value ||
    targetError.value ||
    keywordError.value
  )
    return;
  emit('submit', {
    name: form.name.trim(),
    active: form.active,
    condition_type: form.conditionType,
    inbox_id: chosenId(form.inboxId),
    label_id: chosenId(form.labelId),
    lead_source_id: anySource.value ? null : chosenId(form.leadSourceId),
    any_lead_source: anySource.value,
    whatsapp_flow_id: chosenId(form.whatsappFlowId),
    keyword: form.keyword.trim(),
    funnel_id: chosenId(form.funnelId),
    stage_id: chosenId(form.stageId),
    target_inbox_id: chosenId(form.targetInboxId),
    assignee_id: chosenId(form.funnelId) ? chosenId(form.assigneeId) : null,
  });
};
</script>

<template>
  <form
    class="flex flex-col max-w-3xl gap-5"
    novalidate
    @submit.prevent="onSubmit"
  >
    <Input
      id="crm-lead-rule-name"
      v-model="form.name"
      :label="t('CRM_LEADS.FORM.NAME_LABEL')"
      :placeholder="t('CRM_LEADS.FORM.NAME_PLACEHOLDER')"
      :message="nameError"
      :message-type="nameError ? 'error' : 'info'"
      :maxlength="NAME_MAX"
      :disabled="isSaving"
    />

    <div class="grid gap-5 sm:grid-cols-2">
      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEADS.FORM.CONDITION_LABEL') }}
        </span>
        <Select
          v-model="form.conditionType"
          class="!w-full [&>select]:w-full"
          data-field="condition"
          :options="conditionOptions"
          :placeholder="t('CRM_LEADS.FORM.SELECT_PLACEHOLDER')"
          :error="conditionError"
          :disabled="isSaving"
        />
        <span v-if="conditionError" class="text-sm text-n-ruby-9">
          {{ conditionError }}
        </span>
      </label>

      <label v-if="target" :key="target.field" class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ target.label }}
        </span>
        <Select
          v-model="form[target.field]"
          class="!w-full [&>select]:w-full"
          data-field="target"
          :options="target.options"
          :placeholder="t('CRM_LEADS.FORM.SELECT_PLACEHOLDER')"
          :error="targetError"
          :disabled="isSaving"
        />
        <span v-if="targetError" class="text-sm text-n-ruby-9">
          {{ targetError }}
        </span>
      </label>
      <Input
        v-else-if="form.conditionType === 'first_message'"
        id="crm-lead-rule-keyword"
        v-model="form.keyword"
        :label="t('CRM_LEADS.FORM.KEYWORD_LABEL')"
        :placeholder="t('CRM_LEADS.FORM.KEYWORD_PLACEHOLDER')"
        :message="keywordError"
        :message-type="keywordError ? 'error' : 'info'"
        :maxlength="KEYWORD_MAX"
        :disabled="isSaving"
      />

      <p
        v-if="form.conditionType"
        class="mb-0 text-sm text-n-slate-11 sm:col-span-2"
        data-testid="lead-rule-hint"
      >
        {{ conditionHint(form.conditionType) }}
      </p>
    </div>

    <section
      class="flex flex-col gap-5"
      aria-labelledby="crm-lead-rule-actions-title"
    >
      <div class="flex flex-col gap-0.5">
        <h2
          id="crm-lead-rule-actions-title"
          class="mb-0 text-sm font-semibold text-n-slate-12"
        >
          {{ t('CRM_LEADS.FORM.ACTIONS_TITLE') }}
        </h2>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_LEADS.FORM.ACTIONS_HINT') }}
        </p>
      </div>

      <div class="grid gap-5 sm:grid-cols-2">
        <label class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_LEADS.FORM.FUNNEL_LABEL') }}
          </span>
          <Select
            v-model="form.funnelId"
            class="!w-full [&>select]:w-full"
            data-field="funnel"
            :options="funnelOptions"
            :disabled="isSaving"
          />
          <span class="text-sm font-normal text-n-slate-11">
            {{ funnelHint }}
          </span>
        </label>

        <label v-if="funnel" class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_LEADS.FORM.STAGE_LABEL') }}
          </span>
          <Select
            v-model="form.stageId"
            class="!w-full [&>select]:w-full"
            data-field="stage"
            :options="stageOptions"
            :disabled="isSaving"
          />
        </label>

        <label v-if="funnel" class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_LEADS.FORM.ASSIGNEE_LABEL') }}
          </span>
          <Select
            v-model="form.assigneeId"
            class="!w-full [&>select]:w-full"
            data-field="assignee"
            :options="assigneeOptions"
            :disabled="isSaving"
          />
          <span class="text-sm font-normal text-n-slate-11">
            {{ t('CRM_LEADS.FORM.ASSIGNEE_HINT') }}
          </span>
        </label>

        <label class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_LEADS.FORM.TARGET_INBOX_LABEL') }}
          </span>
          <Select
            v-model="form.targetInboxId"
            class="!w-full [&>select]:w-full"
            data-field="target-inbox"
            :options="targetInboxOptions"
            :disabled="isSaving"
          />
          <span class="text-sm font-normal text-n-slate-11">
            {{ t('CRM_LEADS.FORM.TARGET_INBOX_HINT') }}
          </span>
        </label>
      </div>
    </section>

    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span
          id="crm-lead-rule-active"
          class="text-sm font-medium text-n-slate-12"
        >
          {{ t('CRM_LEADS.FORM.ACTIVE_LABEL') }}
        </span>
        <span id="crm-lead-rule-active-hint" class="text-sm text-n-slate-11">
          {{
            form.active
              ? t('CRM_LEADS.FORM.ACTIVE_HINT_ON')
              : t('CRM_LEADS.FORM.ACTIVE_HINT_OFF')
          }}
        </span>
      </div>
      <Switch
        v-model="form.active"
        class="mt-1"
        :disabled="isSaving"
        aria-labelledby="crm-lead-rule-active"
        aria-describedby="crm-lead-rule-active-hint"
      />
    </div>

    <p v-if="error" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ error }}
    </p>

    <div class="flex items-center gap-2">
      <Button
        type="submit"
        :label="rule ? t('CRM_LEADS.FORM.SAVE') : t('CRM_LEADS.FORM.CREATE')"
        :is-loading="isSaving"
        :disabled="isSaving"
      />
      <Button
        type="button"
        color="slate"
        variant="faded"
        :label="t('CRM_LEADS.RULE.CANCEL')"
        :disabled="isSaving"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
