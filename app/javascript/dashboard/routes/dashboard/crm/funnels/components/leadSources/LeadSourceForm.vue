<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { NO_VALUE } from '../../helpers/constants';
import {
  LEAD_SOURCE_MAPPING_FIELDS,
  LEAD_SOURCE_MAX_LABELS,
  assignableAgents,
  leadSourceInboxes,
} from '../../helpers/leadSources';

// Form of a lead source. It only collects the choices and emits them; the
// page saves them.
const props = defineProps({
  source: { type: Object, default: null },
  funnels: { type: Array, default: () => [] },
  inboxes: { type: Array, default: () => [] },
  agents: { type: Array, default: () => [] },
  labels: { type: Array, default: () => [] },
  isSaving: { type: Boolean, default: false },
  error: { type: String, default: '' },
});

const emit = defineEmits(['submit', 'cancel']);

const { t } = useI18n();

const NAME_MAX = 120;
const PATH_MAX = 100;

const optional = (source, value) => {
  if (!source) return '';
  return value ?? NO_VALUE;
};

const form = reactive({
  name: props.source?.name || '',
  funnelId: props.source?.funnel_id ?? '',
  stageId: props.source?.stage_id ?? '',
  inboxId: optional(props.source, props.source?.inbox_id),
  assigneeId: optional(props.source, props.source?.default_assignee_id),
  labels: [...(props.source?.labels || [])],
  active: props.source ? !!props.source.active : true,
  mapping: Object.fromEntries(
    LEAD_SOURCE_MAPPING_FIELDS.map(field => [
      field,
      props.source?.field_mapping?.[field] || '',
    ])
  ),
});

const submitted = ref(false);
const showMapping = ref(
  Object.values(form.mapping).some(value => !!value.trim())
);

const funnel = computed(
  () => props.funnels.find(item => item.id === Number(form.funnelId)) || null
);

const funnelOptions = computed(() =>
  props.funnels.map(item => ({ value: item.id, label: item.name }))
);

// Leads arrive in open stages; a won or lost stage chosen before stays listed.
const stageOptions = computed(() =>
  (funnel.value?.stages || [])
    .filter(
      stage => stage.kind === 'open' || stage.id === props.source?.stage_id
    )
    .map(stage => ({ value: stage.id, label: stage.name }))
);

const inboxOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_LEAD_SOURCES.FORM.NO_INBOX') },
  ...leadSourceInboxes(props.inboxes).map(inbox => ({
    value: inbox.id,
    label: inbox.name,
  })),
]);

const agentOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_LEAD_SOURCES.FORM.NO_ASSIGNEE') },
  ...assignableAgents(props.agents, funnel.value).map(agent => ({
    value: agent.id,
    label: agent.available_name || agent.name,
  })),
]);

const labelTitles = computed(() =>
  props.labels.map(label => label.title).sort()
);

// Labels saved before and deleted since are still shown, so they can be removed.
const shownLabels = computed(() => {
  const missing = form.labels.filter(
    title => !labelTitles.value.includes(title)
  );
  return [...labelTitles.value, ...missing];
});

const labelsFull = computed(() => form.labels.length >= LEAD_SOURCE_MAX_LABELS);

const toggleLabel = title => {
  if (form.labels.includes(title)) {
    form.labels = form.labels.filter(item => item !== title);
  } else if (!labelsFull.value) {
    form.labels = [...form.labels, title];
  }
};

watch(
  () => form.funnelId,
  (current, previous) => {
    if (previous === undefined || current === previous) return;
    form.stageId = '';
    const stillAllowed = agentOptions.value.some(
      option => option.value === form.assigneeId
    );
    if (!stillAllowed) form.assigneeId = '';
  }
);

const nameError = computed(() =>
  submitted.value && !form.name.trim()
    ? t('CRM_LEAD_SOURCES.FORM.NAME_REQUIRED')
    : ''
);

const funnelError = computed(() =>
  submitted.value && !form.funnelId
    ? t('CRM_LEAD_SOURCES.FORM.FUNNEL_REQUIRED')
    : ''
);

const stageError = computed(() =>
  submitted.value && form.funnelId && !form.stageId
    ? t('CRM_LEAD_SOURCES.FORM.STAGE_REQUIRED')
    : ''
);

const mappingTexts = () => ({
  name: {
    label: t('CRM_LEAD_SOURCES.FORM.MAPPING.FIELDS.NAME'),
    placeholder: t('CRM_LEAD_SOURCES.FORM.MAPPING.DEFAULTS.NAME'),
  },
  email: {
    label: t('CRM_LEAD_SOURCES.FORM.MAPPING.FIELDS.EMAIL'),
    placeholder: t('CRM_LEAD_SOURCES.FORM.MAPPING.DEFAULTS.EMAIL'),
  },
  phone: {
    label: t('CRM_LEAD_SOURCES.FORM.MAPPING.FIELDS.PHONE'),
    placeholder: t('CRM_LEAD_SOURCES.FORM.MAPPING.DEFAULTS.PHONE'),
  },
  title: {
    label: t('CRM_LEAD_SOURCES.FORM.MAPPING.FIELDS.TITLE'),
    placeholder: t('CRM_LEAD_SOURCES.FORM.MAPPING.DEFAULTS.TITLE'),
  },
  value: {
    label: t('CRM_LEAD_SOURCES.FORM.MAPPING.FIELDS.VALUE'),
    placeholder: t('CRM_LEAD_SOURCES.FORM.MAPPING.DEFAULTS.VALUE'),
  },
  notes: {
    label: t('CRM_LEAD_SOURCES.FORM.MAPPING.FIELDS.NOTES'),
    placeholder: t('CRM_LEAD_SOURCES.FORM.MAPPING.DEFAULTS.NOTES'),
  },
});

const mappingFields = computed(() => {
  const texts = mappingTexts();
  return LEAD_SOURCE_MAPPING_FIELDS.map(field => ({ field, ...texts[field] }));
});

const chosenId = value =>
  value === '' || value === NO_VALUE || value === null ? null : Number(value);

const onSubmit = () => {
  submitted.value = true;
  if (nameError.value || funnelError.value || stageError.value) return;
  const fieldMapping = {};
  LEAD_SOURCE_MAPPING_FIELDS.forEach(field => {
    const path = form.mapping[field].trim();
    if (path) fieldMapping[field] = path;
  });
  emit('submit', {
    name: form.name.trim(),
    funnel_id: Number(form.funnelId),
    stage_id: Number(form.stageId),
    inbox_id: chosenId(form.inboxId),
    default_assignee_id: chosenId(form.assigneeId),
    labels: [...form.labels],
    active: form.active,
    field_mapping: fieldMapping,
  });
};
</script>

<template>
  <form class="flex flex-col gap-5" novalidate @submit.prevent="onSubmit">
    <Input
      id="crm-lead-source-name"
      v-model="form.name"
      :label="t('CRM_LEAD_SOURCES.FORM.NAME_LABEL')"
      :placeholder="t('CRM_LEAD_SOURCES.FORM.NAME_PLACEHOLDER')"
      :message="nameError"
      :message-type="nameError ? 'error' : 'info'"
      :maxlength="NAME_MAX"
      :disabled="isSaving"
    />

    <div class="grid gap-5 sm:grid-cols-2">
      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEAD_SOURCES.FORM.FUNNEL_LABEL') }}
        </span>
        <Select
          v-model="form.funnelId"
          class="!w-full [&>select]:w-full"
          data-field="funnel"
          :options="funnelOptions"
          :placeholder="t('CRM_LEAD_SOURCES.SELECT_PLACEHOLDER')"
          :error="funnelError"
          :disabled="isSaving"
        />
        <span v-if="funnelError" class="text-sm text-n-ruby-9">
          {{ funnelError }}
        </span>
      </label>

      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEAD_SOURCES.FORM.STAGE_LABEL') }}
        </span>
        <Select
          v-model="form.stageId"
          class="!w-full [&>select]:w-full"
          data-field="stage"
          :options="stageOptions"
          :placeholder="
            funnel
              ? t('CRM_LEAD_SOURCES.SELECT_PLACEHOLDER')
              : t('CRM_LEAD_SOURCES.FORM.STAGE_PICK_FUNNEL')
          "
          :error="stageError"
          :disabled="isSaving || !funnel"
        />
        <span v-if="stageError" class="text-sm text-n-ruby-9">
          {{ stageError }}
        </span>
      </label>

      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEAD_SOURCES.FORM.INBOX_LABEL') }}
        </span>
        <Select
          v-model="form.inboxId"
          class="!w-full [&>select]:w-full"
          data-field="inbox"
          :options="inboxOptions"
          :placeholder="t('CRM_LEAD_SOURCES.SELECT_PLACEHOLDER')"
          :disabled="isSaving"
        />
        <span class="text-sm text-n-slate-11">
          {{ t('CRM_LEAD_SOURCES.FORM.INBOX_HINT') }}
        </span>
      </label>

      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEAD_SOURCES.FORM.ASSIGNEE_LABEL') }}
        </span>
        <Select
          v-model="form.assigneeId"
          class="!w-full [&>select]:w-full"
          data-field="assignee"
          :options="agentOptions"
          :placeholder="t('CRM_LEAD_SOURCES.SELECT_PLACEHOLDER')"
          :disabled="isSaving || !funnel"
        />
        <span class="text-sm text-n-slate-11">
          {{ t('CRM_LEAD_SOURCES.FORM.ASSIGNEE_HINT') }}
        </span>
      </label>
    </div>

    <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
      <legend class="mb-1 text-sm font-medium text-n-slate-12">
        {{ t('CRM_LEAD_SOURCES.FORM.LABELS_LABEL') }}
      </legend>
      <p v-if="!shownLabels.length" class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_LEAD_SOURCES.FORM.NO_LABELS') }}
      </p>
      <div v-else class="flex flex-wrap gap-2">
        <label
          v-for="title in shownLabels"
          :key="title"
          class="inline-flex items-center gap-1.5 px-2 py-1 text-sm border rounded-md cursor-pointer border-n-weak text-n-slate-12 has-[:checked]:bg-n-alpha-2 has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
        >
          <input
            type="checkbox"
            class="m-0"
            :value="title"
            :checked="form.labels.includes(title)"
            :disabled="
              isSaving || (labelsFull && !form.labels.includes(title))
            "
            @change="toggleLabel(title)"
          />
          {{ title }}
        </label>
      </div>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_LEAD_SOURCES.FORM.LABELS_HINT') }}
      </p>
    </fieldset>

    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span
          id="crm-lead-source-active"
          class="text-sm font-medium text-n-slate-12"
        >
          {{ t('CRM_LEAD_SOURCES.FORM.ACTIVE_LABEL') }}
        </span>
        <span id="crm-lead-source-active-hint" class="text-sm text-n-slate-11">
          {{ t('CRM_LEAD_SOURCES.FORM.ACTIVE_HINT') }}
        </span>
      </div>
      <Switch
        v-model="form.active"
        class="mt-1"
        :disabled="isSaving"
        aria-labelledby="crm-lead-source-active"
        aria-describedby="crm-lead-source-active-hint"
      />
    </div>

    <section class="flex flex-col gap-3 border rounded-xl border-n-weak">
      <button
        type="button"
        class="flex items-center justify-between w-full gap-2 px-4 py-3 text-sm font-medium text-start text-n-slate-12"
        :aria-expanded="showMapping"
        aria-controls="crm-lead-source-mapping"
        @click="showMapping = !showMapping"
      >
        {{ t('CRM_LEAD_SOURCES.FORM.MAPPING.TITLE') }}
        <span
          class="size-4"
          :class="
            showMapping ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
          "
          aria-hidden="true"
        />
      </button>
      <div
        v-show="showMapping"
        id="crm-lead-source-mapping"
        class="flex flex-col gap-4 px-4 pb-4"
      >
        <p class="text-sm text-n-slate-11 mb-0">
          {{ t('CRM_LEAD_SOURCES.FORM.MAPPING.DESCRIPTION') }}
        </p>
        <div class="grid gap-4 sm:grid-cols-2">
          <Input
            v-for="item in mappingFields"
            :id="`crm-lead-source-mapping-${item.field}`"
            :key="item.field"
            v-model="form.mapping[item.field]"
            :label="item.label"
            :placeholder="item.placeholder"
            :maxlength="PATH_MAX"
            :disabled="isSaving"
          />
        </div>
      </div>
    </section>

    <p v-if="error" role="alert" class="text-sm text-n-ruby-11 mb-0">
      {{ error }}
    </p>

    <div class="flex items-center gap-2">
      <Button
        type="submit"
        :label="
          source
            ? t('CRM_LEAD_SOURCES.FORM.SAVE')
            : t('CRM_LEAD_SOURCES.FORM.CREATE')
        "
        :is-loading="isSaving"
        :disabled="isSaving"
      />
      <Button
        type="button"
        color="slate"
        variant="faded"
        :label="t('CRM_LEAD_SOURCES.CANCEL')"
        :disabled="isSaving"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
