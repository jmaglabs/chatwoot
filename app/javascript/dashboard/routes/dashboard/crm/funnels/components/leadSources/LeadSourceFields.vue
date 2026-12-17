<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  LEAD_SOURCE_CUSTOM_TYPES,
  LEAD_SOURCE_DEFAULT_FORM_NAMES,
  LEAD_SOURCE_FIELD_KEY_MAX,
  LEAD_SOURCE_FIXED_FIELDS,
  LEAD_SOURCE_MAX_CUSTOM_FIELDS,
  customFieldError,
  fieldKeyFromLabel,
  formNameErrors,
  isCustomField,
} from '../../helpers/leadSources';

// "Campos do formulário": which fields the address reads, under which name,
// and which ones a lead must send. Nome, e-mail and telefone are always read;
// the other standard fields and the custom ones can be turned off.
defineProps({
  disabled: { type: Boolean, default: false },
  // Source saved before the contact rule: it can still turn the rule on.
  legacy: { type: Boolean, default: false },
});

const fields = defineModel({ type: Array, required: true });
const requireContact = defineModel('requireContact', {
  type: Boolean,
  default: true,
});

const { t } = useI18n();

const LABEL_MAX = 60;
const FORM_KEY_MAX = 100;
const INPUT_CLASS =
  'block w-full min-w-0 px-3 py-1.5 m-0 text-sm rounded-lg bg-n-alpha-black2 text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-weak border-0 placeholder:text-n-slate-10 focus:outline-n-brand disabled:opacity-50 disabled:cursor-not-allowed';

const standardNames = () => ({
  name: t('CRM_LEAD_SOURCES.FORM.FIELDS.NAMES.NAME'),
  email: t('CRM_LEAD_SOURCES.FORM.FIELDS.NAMES.EMAIL'),
  phone: t('CRM_LEAD_SOURCES.FORM.FIELDS.NAMES.PHONE'),
  title: t('CRM_LEAD_SOURCES.FORM.FIELDS.NAMES.TITLE'),
  value: t('CRM_LEAD_SOURCES.FORM.FIELDS.NAMES.VALUE'),
  notes: t('CRM_LEAD_SOURCES.FORM.FIELDS.NAMES.NOTES'),
});

const typeNames = () => ({
  text: t('CRM_LEAD_SOURCES.FORM.FIELDS.TYPES.TEXT'),
  number: t('CRM_LEAD_SOURCES.FORM.FIELDS.TYPES.NUMBER'),
  date: t('CRM_LEAD_SOURCES.FORM.FIELDS.TYPES.DATE'),
  list: t('CRM_LEAD_SOURCES.FORM.FIELDS.TYPES.LIST'),
  checkbox: t('CRM_LEAD_SOURCES.FORM.FIELDS.TYPES.CHECKBOX'),
});

const typeOptions = computed(() => {
  const names = typeNames();
  return LEAD_SOURCE_CUSTOM_TYPES.map(type => ({
    value: type,
    label: names[type],
  }));
});

const isFixed = field =>
  !isCustomField(field) && LEAD_SOURCE_FIXED_FIELDS.includes(field.key);

const alwaysRequired = field =>
  requireContact.value && !isCustomField(field) && field.key === 'name';

const fieldTitle = field =>
  isCustomField(field)
    ? field.label || field.key
    : standardNames()[field.key] || field.key;

const fieldKind = field => {
  if (isCustomField(field)) {
    return t('CRM_LEAD_SOURCES.FORM.FIELDS.CUSTOM_KIND', {
      type: typeNames()[field.type] || field.type,
      key: field.key,
    });
  }
  return isFixed(field)
    ? t('CRM_LEAD_SOURCES.FORM.FIELDS.FIXED')
    : t('CRM_LEAD_SOURCES.FORM.FIELDS.STANDARD');
};

const defaultFormName = field =>
  LEAD_SOURCE_DEFAULT_FORM_NAMES[field.key] || field.key;

const nameErrors = computed(() => formNameErrors(fields.value));

const nameError = field => {
  const code = nameErrors.value[field.key];
  return code ? t(`CRM_LEAD_SOURCES.FORM.FIELDS.ERRORS.FORM_NAME_${code}`) : '';
};

const customCount = computed(
  () => fields.value.filter(field => isCustomField(field)).length
);

const update = (index, patch) => {
  fields.value = fields.value.map((field, i) => {
    if (i !== index) return field;
    const next = { ...field, ...patch };
    if (!next.enabled) next.required = false;
    return next;
  });
};

const remove = index => {
  fields.value = fields.value.filter((_, i) => i !== index);
};

const optionsText = field => (field.options || []).join('\n');
const splitOptions = text => text.split('\n');

// New custom field.
const adding = ref(false);
const addTried = ref(false);
const keyEdited = ref(false);
const draft = reactive({
  label: '',
  key: '',
  type: 'text',
  options: [],
  required: false,
});

const draftError = computed(() => {
  if (!addTried.value) return '';
  const code = customFieldError(draft, fields.value);
  return code ? t(`CRM_LEAD_SOURCES.FORM.FIELDS.ERRORS.${code}`) : '';
});

const openAdd = () => {
  Object.assign(draft, {
    label: '',
    key: '',
    type: 'text',
    options: [],
    required: false,
  });
  keyEdited.value = false;
  addTried.value = false;
  adding.value = true;
};

const onDraftLabel = value => {
  draft.label = value;
  if (!keyEdited.value) draft.key = fieldKeyFromLabel(value);
};

const onDraftKey = value => {
  keyEdited.value = true;
  draft.key = value.toLowerCase();
};

const addField = () => {
  addTried.value = true;
  if (customFieldError(draft, fields.value)) return;
  fields.value = [
    ...fields.value,
    {
      key: draft.key,
      kind: 'custom',
      label: draft.label.trim(),
      type: draft.type,
      options: draft.type === 'list' ? [...draft.options] : [],
      enabled: true,
      required: draft.required,
      form_key: '',
    },
  ];
  adding.value = false;
};
</script>

<template>
  <section
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
    aria-labelledby="crm-lead-source-fields-title"
  >
    <div class="flex flex-col gap-1">
      <h3
        id="crm-lead-source-fields-title"
        class="text-sm font-medium text-n-slate-12 mb-0"
      >
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.TITLE') }}
      </h3>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="requireContact && !legacy"
      class="px-3 py-2 text-sm rounded-lg bg-n-alpha-2 text-n-slate-12 mb-0"
      data-minimum
    >
      {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.MINIMUM') }}
    </p>
    <div
      v-else
      class="flex flex-col gap-2 px-3 py-2 text-sm rounded-lg bg-n-amber-3 text-n-amber-11"
      data-legacy
    >
      <p class="mb-0">{{ t('CRM_LEAD_SOURCES.FORM.FIELDS.LEGACY') }}</p>
      <label
        class="inline-flex items-start gap-2 font-normal leading-normal cursor-pointer"
      >
        <input
          v-model="requireContact"
          type="checkbox"
          class="m-0 mt-0.5"
          data-require-contact
          :disabled="disabled"
        />
        <span>{{ t('CRM_LEAD_SOURCES.FORM.FIELDS.LEGACY_SWITCH') }}</span>
      </label>
    </div>

    <ul class="flex flex-col gap-2 p-0 m-0 list-none">
      <li
        v-for="(field, index) in fields"
        :key="`${field.kind}-${field.key}`"
        class="flex flex-col gap-3 p-3 border rounded-lg border-n-weak"
        :data-field-key="field.key"
      >
        <div class="flex items-start gap-2">
          <div class="flex flex-col flex-1 min-w-0">
            <span
              :id="`crm-lead-source-field-${field.key}`"
              class="text-sm font-medium text-n-slate-12 break-words"
            >
              {{ fieldTitle(field) }}
            </span>
            <span class="text-xs text-n-slate-11 break-words">
              {{ fieldKind(field) }}
            </span>
          </div>
          <Button
            v-if="field.kind === 'custom'"
            icon="i-lucide-trash-2"
            size="xs"
            color="ruby"
            variant="ghost"
            type="button"
            data-action="remove-field"
            :aria-label="
              t('CRM_LEAD_SOURCES.FORM.FIELDS.REMOVE', {
                name: fieldTitle(field),
              })
            "
            :disabled="disabled"
            @click="remove(index)"
          />
        </div>

        <div v-if="field.kind === 'custom'" class="flex flex-col gap-3">
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.LABEL') }}
            <input
              :value="field.label"
              :class="INPUT_CLASS"
              :maxlength="LABEL_MAX"
              :disabled="disabled"
              data-input="label"
              @input="update(index, { label: $event.target.value })"
            />
          </label>
          <label
            v-if="field.type === 'list'"
            class="flex flex-col gap-1 text-sm text-n-slate-12"
          >
            {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.OPTIONS') }}
            <textarea
              :value="optionsText(field)"
              :class="INPUT_CLASS"
              rows="3"
              :disabled="disabled"
              data-input="options"
              @input="
                update(index, { options: splitOptions($event.target.value) })
              "
            />
          </label>
        </div>

        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.FORM_NAME') }}
          <input
            :value="field.form_key"
            :class="INPUT_CLASS"
            :placeholder="defaultFormName(field)"
            :maxlength="FORM_KEY_MAX"
            :disabled="disabled || !field.enabled"
            :aria-invalid="!!nameError(field)"
            class="font-mono"
            data-input="form-name"
            @input="update(index, { form_key: $event.target.value })"
          />
          <span v-if="nameError(field)" class="text-xs text-n-ruby-11">
            {{ nameError(field) }}
          </span>
        </label>

        <div class="flex flex-wrap items-center gap-x-5 gap-y-2">
          <span class="inline-flex items-center gap-2 text-sm text-n-slate-12">
            <Switch
              :model-value="field.enabled"
              :disabled="disabled || isFixed(field)"
              :aria-labelledby="`crm-lead-source-field-${field.key}-use`"
              data-input="enabled"
              @update:model-value="update(index, { enabled: $event })"
            />
            <span :id="`crm-lead-source-field-${field.key}-use`">
              {{
                isFixed(field)
                  ? t('CRM_LEAD_SOURCES.FORM.FIELDS.ALWAYS_USED')
                  : t('CRM_LEAD_SOURCES.FORM.FIELDS.USE')
              }}
            </span>
          </span>
          <label
            class="inline-flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
          >
            <input
              type="checkbox"
              class="m-0"
              data-input="required"
              :checked="alwaysRequired(field) || field.required"
              :disabled="disabled || !field.enabled || alwaysRequired(field)"
              @change="update(index, { required: $event.target.checked })"
            />
            {{
              alwaysRequired(field)
                ? t('CRM_LEAD_SOURCES.FORM.FIELDS.ALWAYS_REQUIRED')
                : t('CRM_LEAD_SOURCES.FORM.FIELDS.REQUIRED')
            }}
          </label>
        </div>
      </li>
    </ul>

    <div
      v-if="adding"
      class="flex flex-col gap-3 p-3 border rounded-lg border-n-weak bg-n-alpha-1"
      data-add-form
    >
      <h4 class="text-sm font-medium text-n-slate-12 mb-0">
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.ADD_TITLE') }}
      </h4>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.LABEL') }}
        <input
          :value="draft.label"
          :class="INPUT_CLASS"
          :placeholder="t('CRM_LEAD_SOURCES.FORM.FIELDS.LABEL_PLACEHOLDER')"
          :maxlength="LABEL_MAX"
          data-draft="label"
          @input="onDraftLabel($event.target.value)"
        />
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.KEY') }}
        <input
          :value="draft.key"
          :class="INPUT_CLASS"
          class="font-mono"
          :maxlength="LEAD_SOURCE_FIELD_KEY_MAX"
          data-draft="key"
          @input="onDraftKey($event.target.value)"
        />
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.KEY_HINT') }}
        </span>
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.TYPE') }}
        <Select
          v-model="draft.type"
          class="!w-full [&>select]:w-full"
          data-draft="type"
          :options="typeOptions"
        />
      </label>
      <label
        v-if="draft.type === 'list'"
        class="flex flex-col gap-1 text-sm text-n-slate-12"
      >
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.OPTIONS') }}
        <textarea
          :value="draft.options.join('\n')"
          :class="INPUT_CLASS"
          rows="3"
          data-draft="options"
          @input="draft.options = splitOptions($event.target.value)"
        />
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.OPTIONS_HINT') }}
        </span>
      </label>
      <label
        class="inline-flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          v-model="draft.required"
          type="checkbox"
          class="m-0"
          data-draft="required"
        />
        {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.REQUIRED') }}
      </label>
      <p v-if="draftError" role="alert" class="text-sm text-n-ruby-11 mb-0">
        {{ draftError }}
      </p>
      <div class="flex flex-wrap items-center gap-2">
        <Button
          type="button"
          size="sm"
          data-action="confirm-add"
          :label="t('CRM_LEAD_SOURCES.FORM.FIELDS.ADD_CONFIRM')"
          @click="addField"
        />
        <Button
          type="button"
          size="sm"
          color="slate"
          variant="faded"
          :label="t('CRM_LEAD_SOURCES.CANCEL')"
          @click="adding = false"
        />
      </div>
    </div>
    <div v-else class="flex flex-col items-start gap-1">
      <Button
        type="button"
        size="sm"
        color="slate"
        variant="faded"
        icon="i-lucide-plus"
        data-action="add-field"
        :label="t('CRM_LEAD_SOURCES.FORM.FIELDS.ADD')"
        :disabled="disabled || customCount >= LEAD_SOURCE_MAX_CUSTOM_FIELDS"
        @click="openAdd"
      />
      <p
        v-if="customCount >= LEAD_SOURCE_MAX_CUSTOM_FIELDS"
        class="text-xs text-n-slate-11 mb-0"
      >
        {{
          t('CRM_LEAD_SOURCES.FORM.FIELDS.LIMIT', {
            max: LEAD_SOURCE_MAX_CUSTOM_FIELDS,
          })
        }}
      </p>
    </div>

    <p class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_LEAD_SOURCES.FORM.FIELDS.OTHERS') }}
    </p>
  </section>
</template>
