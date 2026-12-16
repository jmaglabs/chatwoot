<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  LIMITS,
  TRIGGER_TYPES,
  TRIGGERS_COMING_SOON,
} from '../helpers/constants';

// When the follow-up starts (trigger and its settings) and whether a reply of
// the customer stops it.
const props = defineProps({
  funnels: { type: Array, default: () => [] },
  inboxes: { type: Array, default: () => [] },
  leadSources: { type: Array, default: () => [] },
  error: { type: String, default: '' },
});

const triggerType = defineModel('triggerType', { type: String, default: '' });
const triggerConfig = defineModel('triggerConfig', {
  type: Object,
  default: () => ({}),
});
const stopOnReply = defineModel('stopOnReply', {
  type: Boolean,
  default: true,
});

const { t } = useI18n();

const ANY_SOURCE = 'any';

const placeholder = computed(() => t('CRM_FOLLOWUPS.SELECT_PLACEHOLDER'));
const config = computed(() => triggerConfig.value || {});

const setConfig = changes => {
  triggerConfig.value = { ...config.value, ...changes };
};

// "Any source" is a real choice: the select stays blank until it is picked
// (or until the saved flow already listens to every source).
const anySourceChosen = ref(
  triggerType.value === 'lead_received' && !config.value.lead_source_id
);
const sourceSelectValue = computed(() => {
  if (config.value.lead_source_id) return config.value.lead_source_id;
  return anySourceChosen.value ? ANY_SOURCE : '';
});
const triggerOptions = computed(() =>
  TRIGGER_TYPES.map(type => ({
    value: type,
    label: TRIGGERS_COMING_SOON.includes(type)
      ? t('CRM_FOLLOWUPS.TRIGGERS.COMING_SOON', {
          name: t(`CRM_FOLLOWUPS.TRIGGERS.${type}`),
        })
      : t(`CRM_FOLLOWUPS.TRIGGERS.${type}`),
  }))
);

// A new trigger starts with empty settings.
const onTriggerType = value => {
  triggerType.value = value;
  triggerConfig.value = {};
  anySourceChosen.value = false;
};

const funnelOptions = computed(() =>
  props.funnels.map(funnel => ({ value: funnel.id, label: funnel.name }))
);
const stageOptions = computed(() => {
  const funnel = props.funnels.find(
    item => String(item.id) === String(config.value.funnel_id)
  );
  return (funnel?.stages || []).map(stage => ({
    value: stage.id,
    label: stage.name,
  }));
});
const sourceOptions = computed(() => [
  { value: ANY_SOURCE, label: t('CRM_FOLLOWUPS.TRIGGER.ANY_SOURCE') },
  ...props.leadSources.map(source => ({
    value: source.id,
    label: source.name,
  })),
]);
const onSourceSelect = value => {
  const next = { ...config.value };
  anySourceChosen.value = value === ANY_SOURCE;
  if (value === ANY_SOURCE) delete next.lead_source_id;
  else next.lead_source_id = value;
  triggerConfig.value = next;
};

const selectedInboxes = computed(() =>
  (config.value.inbox_ids || []).map(String)
);
const toggleInbox = id => {
  const ids = selectedInboxes.value.includes(String(id))
    ? (config.value.inbox_ids || []).filter(item => String(item) !== String(id))
    : [...(config.value.inbox_ids || []), id];
  setConfig({ inbox_ids: ids });
};
const toInteger = value => {
  const number = parseInt(value, 10);
  return Number.isNaN(number) ? '' : number;
};
</script>

<template>
  <div class="flex flex-col gap-5" data-test="trigger-editor">
    <p
      v-if="error"
      role="alert"
      class="p-3 mb-0 text-sm border rounded-lg border-n-ruby-8 text-n-ruby-11"
    >
      {{ error }}
    </p>
    <label class="flex flex-col gap-1">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('CRM_FOLLOWUPS.TRIGGER.TYPE') }}
      </span>
      <Select
        :model-value="triggerType || ''"
        class="!w-full [&>select]:w-full"
        data-field="trigger-type"
        :options="triggerOptions"
        :placeholder="placeholder"
        @update:model-value="onTriggerType"
      />
      <span v-if="triggerType" class="text-sm text-n-slate-11">
        {{ t(`CRM_FOLLOWUPS.TRIGGER.HINTS.${triggerType}`) }}
      </span>
    </label>

    <template v-if="triggerType === 'silence'">
      <Input
        :model-value="config.silence_hours ?? ''"
        type="number"
        :min="String(LIMITS.SILENCE_HOURS_MIN)"
        :max="String(LIMITS.SILENCE_HOURS_MAX)"
        :label="t('CRM_FOLLOWUPS.TRIGGER.SILENCE_HOURS')"
        :message="
          t('CRM_FOLLOWUPS.TRIGGER.SILENCE_HOURS_HINT', {
            min: LIMITS.SILENCE_HOURS_MIN,
            max: LIMITS.SILENCE_HOURS_MAX,
          })
        "
        data-field="silence-hours"
        @update:model-value="
          value => setConfig({ silence_hours: toInteger(value) })
        "
      />
      <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
        <legend class="mb-1 text-sm font-medium text-n-slate-12">
          {{ t('CRM_FOLLOWUPS.TRIGGER.INBOXES') }}
        </legend>
        <div class="flex flex-wrap gap-2">
          <label
            v-for="inbox in inboxes"
            :key="inbox.id"
            class="inline-flex items-center gap-1.5 px-2 py-1 text-sm border rounded-md cursor-pointer border-n-weak text-n-slate-12 has-[:checked]:bg-n-alpha-2 has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
          >
            <input
              type="checkbox"
              class="m-0"
              :checked="selectedInboxes.includes(String(inbox.id))"
              @change="toggleInbox(inbox.id)"
            />
            {{ inbox.name }}
          </label>
        </div>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.TRIGGER.INBOXES_HINT') }}
        </p>
      </fieldset>
    </template>

    <div v-if="triggerType === 'stage_entered'" class="grid grid-cols-2 gap-3">
      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_FOLLOWUPS.EDITOR.FUNNEL') }}
        </span>
        <Select
          :model-value="config.funnel_id || ''"
          class="!w-full [&>select]:w-full"
          data-field="trigger-funnel"
          :options="funnelOptions"
          :placeholder="placeholder"
          @update:model-value="
            value => setConfig({ funnel_id: value, stage_id: '' })
          "
        />
      </label>
      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_FOLLOWUPS.EDITOR.STAGE') }}
        </span>
        <Select
          :model-value="config.stage_id || ''"
          class="!w-full [&>select]:w-full"
          data-field="trigger-stage"
          :options="stageOptions"
          :placeholder="placeholder"
          :disabled="!config.funnel_id"
          @update:model-value="value => setConfig({ stage_id: value })"
        />
      </label>
    </div>

    <label v-if="triggerType === 'lead_received'" class="flex flex-col gap-1">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('CRM_FOLLOWUPS.TRIGGER.LEAD_SOURCE') }}
      </span>
      <Select
        :model-value="sourceSelectValue"
        class="!w-full [&>select]:w-full"
        data-field="trigger-lead-source"
        :options="sourceOptions"
        :placeholder="placeholder"
        @update:model-value="onSourceSelect"
      />
    </label>

    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span
          id="crm-followup-stop-on-reply"
          class="text-sm font-medium text-n-slate-12"
        >
          {{ t('CRM_FOLLOWUPS.TRIGGER.STOP_ON_REPLY') }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.TRIGGER.STOP_ON_REPLY_HINT') }}
        </span>
      </div>
      <Switch
        v-model="stopOnReply"
        aria-labelledby="crm-followup-stop-on-reply"
        data-field="stop-on-reply"
      />
    </div>
  </div>
</template>
