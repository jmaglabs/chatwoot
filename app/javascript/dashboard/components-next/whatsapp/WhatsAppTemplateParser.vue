<script setup>
/**
 * This component handles parsing and sending WhatsApp message templates.
 * It works as follows:
 * 1. Displays the message as WhatsApp shows it, with the variables highlighted.
 * 2. Generates input fields for each variable in the template.
 * 3. Validates that all variables are filled before sending.
 * 4. Replaces placeholders with user-provided values.
 * 5. Emits events to send the processed message or reset the template.
 */
import { ref, computed, onMounted, watch } from 'vue';
import { useVuelidate } from '@vuelidate/core';
import { requiredIf } from '@vuelidate/validators';
import { useI18n } from 'vue-i18n';

import { isWhatsAppComplete } from '@chatwoot/utils';
import Input from 'dashboard/components-next/input/Input.vue';
import TemplateBubble from './templatePicker/TemplateBubble.vue';
import { variableExamples, variableLabel } from './templatePicker/helpers';
import {
  buildTemplateParameters,
  allKeysRequired,
  COMPONENT_TYPES,
  MEDIA_FORMATS,
  findComponentByType,
  renderTemplatePreview,
} from 'dashboard/helper/templateHelper';

const props = defineProps({
  template: {
    type: Object,
    default: () => ({}),
    validator: value => {
      if (!value || typeof value !== 'object') return false;
      if (!value.components || !Array.isArray(value.components)) return false;
      return true;
    },
  },
  sendRenderedContent: {
    type: Boolean,
    default: false,
  },
  // Preview and fields side by side when there is room.
  wide: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['sendMessage', 'resetTemplate', 'back']);

const { t } = useI18n();

const processedParams = ref({});

const headerComponent = computed(() => {
  return findComponentByType(props.template, COMPONENT_TYPES.HEADER);
});

const bodyComponent = computed(() => {
  return findComponentByType(props.template, COMPONENT_TYPES.BODY);
});

const bodyText = computed(() => {
  return bodyComponent.value?.text || '';
});

const headerText = computed(() => {
  return headerComponent.value?.format === 'TEXT'
    ? headerComponent.value?.text || ''
    : '';
});

const hasMediaHeader = computed(() =>
  MEDIA_FORMATS.includes(headerComponent.value?.format)
);

const mediaFormat = computed(() => headerComponent.value?.format);

const isDocumentTemplate = computed(() => {
  return headerComponent.value?.format?.toLowerCase() === 'document';
});

const hasBodyVariables = computed(() => {
  return bodyText.value?.match(/{{([^}]+)}}/g) !== null;
});

const hasTextHeaderVariables = computed(() => {
  return headerText.value?.match(/{{([^}]+)}}/g) !== null;
});

const hasVariables = computed(
  () => hasBodyVariables.value || hasTextHeaderVariables.value
);

const renderedHeader = computed(() => {
  return renderTemplatePreview(
    headerText.value,
    processedParams.value.header || {}
  );
});

const renderedTemplate = computed(() => {
  return renderTemplatePreview(
    bodyText.value,
    processedParams.value.body || {}
  );
});

// The fields the person fills, with Meta's sample as a hint.
const textFields = (section, component) => {
  const examples = variableExamples(component);
  return Object.keys(processedParams.value[section] || {}).map(key => ({
    key,
    label: variableLabel(t, key).replace(/^./u, letter => letter.toUpperCase()),
    placeholder: examples[key]
      ? t('WHATSAPP_TEMPLATES.PARSER.EXAMPLE', { example: examples[key] })
      : '',
  }));
};

const headerFields = computed(() =>
  hasMediaHeader.value ? [] : textFields('header', headerComponent.value)
);
const bodyFields = computed(() => textFields('body', bodyComponent.value));

// Only some buttons take a parameter, so the list may have holes.
const buttonFields = computed(() => {
  const buttons =
    findComponentByType(props.template, COMPONENT_TYPES.BUTTONS)?.buttons || [];
  return (processedParams.value.buttons || [])
    .map((button, index) => ({
      button,
      index,
      label:
        buttons[index]?.text ||
        t('WHATSAPP_TEMPLATES.PARSER.BUTTON_LABEL', { index: index + 1 }),
    }))
    .filter(({ button }) => button);
});

const hasFields = computed(
  () =>
    hasMediaHeader.value ||
    headerFields.value.length + bodyFields.value.length > 0 ||
    buttonFields.value.length > 0
);

// Completeness validation is shared with the mobile app via @chatwoot/utils.
const isFormInvalid = computed(
  () => !isWhatsAppComplete(props.template, processedParams.value)
);

const v$ = useVuelidate(
  {
    processedParams: {
      requiredIfKeysPresent: requiredIf(hasVariables),
      allKeysRequired,
    },
  },
  { processedParams }
);

const initializeTemplateParameters = () => {
  processedParams.value = buildTemplateParameters(
    props.template,
    hasMediaHeader.value
  );
};

const updateMediaUrl = value => {
  processedParams.value.header ??= {};
  processedParams.value.header.media_url = value;
};

const updateMediaName = value => {
  processedParams.value.header ??= {};
  processedParams.value.header.media_name = value;
};

const sendMessage = () => {
  v$.value.$touch();
  if (v$.value.$invalid) return;

  const { name, category, language, namespace } = props.template;

  const payload = {
    message: props.sendRenderedContent
      ? renderedTemplate.value
      : bodyText.value,
    pendingMessageContent: renderedTemplate.value,
    templateParams: {
      name,
      category,
      language,
      namespace,
      content_mode: props.sendRenderedContent ? 'rendered' : 'raw_template',
      processed_params: processedParams.value,
    },
  };
  emit('sendMessage', payload);
};

const resetTemplate = () => {
  emit('resetTemplate');
};

const goBack = () => {
  emit('back');
};

onMounted(initializeTemplateParameters);

watch(
  () => props.template,
  () => {
    initializeTemplateParameters();
    v$.value.$reset();
  },
  { deep: true }
);

defineExpose({
  processedParams,
  hasVariables,
  hasMediaHeader,
  isDocumentTemplate,
  headerComponent,
  renderedHeader,
  renderedTemplate,
  isFormInvalid,
  v$,
  updateMediaUrl,
  updateMediaName,
  sendMessage,
  resetTemplate,
  goBack,
});
</script>

<template>
  <div class="flex flex-col min-h-0">
    <div
      class="grid flex-1 min-h-0 gap-5 px-4 pb-4 overflow-y-auto content-start overscroll-contain"
      :class="{ 'sm:px-6 sm:pb-6 sm:grid-cols-2 sm:gap-6': wide }"
    >
      <section class="min-w-0">
        <h3 class="mb-2 text-xs font-medium text-n-slate-11">
          {{ t('WHATSAPP_TEMPLATES.PARSER.PREVIEW') }}
        </h3>
        <TemplateBubble
          :template="template"
          :values="processedParams"
          :media-name="processedParams.header?.media_name"
        />
      </section>

      <section class="flex flex-col min-w-0 gap-5">
        <p v-if="!hasFields" class="mb-0 text-sm text-n-slate-11 sm:mt-6">
          {{ t('WHATSAPP_TEMPLATES.PARSER.NO_FIELDS') }}
        </p>

        <div v-if="hasMediaHeader" class="flex flex-col gap-3">
          <Input
            :model-value="processedParams.header?.media_url || ''"
            type="url"
            :label="t(`WHATSAPP_TEMPLATES.PARSER.MEDIA_LINK.${mediaFormat}`)"
            placeholder="https://"
            @update:model-value="updateMediaUrl"
          />
          <Input
            v-if="isDocumentTemplate"
            :model-value="processedParams.header?.media_name || ''"
            type="text"
            :label="t('WHATSAPP_TEMPLATES.PARSER.DOCUMENT_NAME')"
            :placeholder="
              t('WHATSAPP_TEMPLATES.PARSER.EXAMPLE', {
                example: 'Comprovante_2025.pdf',
              })
            "
            @update:model-value="updateMediaName"
          />
        </div>

        <!-- Text Header Variables Section -->
        <div v-if="headerFields.length" class="flex flex-col gap-3">
          <h3 class="mb-0 text-xs font-medium text-n-slate-11">
            {{ t('WHATSAPP_TEMPLATES.PARSER.HEADER_VARIABLES_LABEL') }}
          </h3>
          <Input
            v-for="field in headerFields"
            :key="`header-${field.key}`"
            v-model="processedParams.header[field.key]"
            type="text"
            :label="field.label"
            :placeholder="field.placeholder"
          />
        </div>

        <!-- Body Variables Section -->
        <div v-if="bodyFields.length" class="flex flex-col gap-3">
          <h3 class="mb-0 text-xs font-medium text-n-slate-11">
            {{ t('WHATSAPP_TEMPLATES.PARSER.VARIABLES_LABEL') }}
          </h3>
          <Input
            v-for="field in bodyFields"
            :key="`body-${field.key}`"
            v-model="processedParams.body[field.key]"
            type="text"
            :label="field.label"
            :placeholder="field.placeholder"
          />
        </div>

        <!-- Button Variables Section -->
        <div v-if="buttonFields.length" class="flex flex-col gap-3">
          <h3 class="mb-0 text-xs font-medium text-n-slate-11">
            {{ t('WHATSAPP_TEMPLATES.PARSER.BUTTON_PARAMETERS') }}
          </h3>
          <Input
            v-for="field in buttonFields"
            :key="`button-${field.index}`"
            v-model="processedParams.buttons[field.index].parameter"
            type="text"
            :label="field.label"
            :placeholder="t('WHATSAPP_TEMPLATES.PARSER.BUTTON_PARAMETER')"
          />
        </div>

        <p
          v-if="v$.$dirty && v$.$invalid"
          role="alert"
          class="px-3 py-2 mb-0 text-sm rounded-lg bg-n-ruby-3 text-n-ruby-11"
        >
          {{ t('WHATSAPP_TEMPLATES.PARSER.FORM_ERROR_MESSAGE') }}
        </p>
      </section>
    </div>

    <div
      class="flex flex-wrap items-center justify-end gap-x-3 gap-y-2 px-4 py-3 border-t shrink-0 border-n-weak"
      :class="{ 'sm:px-6': wide }"
    >
      <p
        v-if="isFormInvalid"
        class="w-full mb-0 text-xs text-n-slate-11"
        :class="{ 'sm:w-auto sm:flex-1': wide }"
      >
        {{ t('WHATSAPP_TEMPLATES.PARSER.FORM_ERROR_MESSAGE') }}
      </p>
      <slot
        name="actions"
        :send-message="sendMessage"
        :reset-template="resetTemplate"
        :go-back="goBack"
        :is-valid="!v$.$invalid"
        :disabled="isFormInvalid"
      />
    </div>
  </div>
</template>
