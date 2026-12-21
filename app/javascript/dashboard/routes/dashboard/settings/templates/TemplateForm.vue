<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { useLocale } from 'shared/composables/useLocale';
import InboxesAPI from 'dashboard/api/inboxes';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';
import BackButton from 'dashboard/components/widgets/BackButton.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import FieldError from './components/FieldError.vue';
import TemplateButtonsEditor from './components/TemplateButtonsEditor.vue';
import WhatsappTemplateBubble from './components/WhatsappTemplateBubble.vue';
import {
  buildPayload,
  CATEGORIES,
  EDITABLE_STATUSES,
  emptyForm,
  formFromTemplate,
  HEADER_FORMATS,
  headerMediaUrl,
  isMediaFormat,
  isSupportedTemplate,
  LIMITS,
  nextVariable,
  normalizeName,
  SAMPLE_RULES,
  sampleCount,
  sampleFileError,
  TEMPLATE_LANGUAGES,
  validateForm,
} from './templateForm';

const store = useStore();
const route = useRoute();
const router = useRouter();
const { t } = useI18n();
const { resolvedLocale } = useLocale();
const { accountScopedRoute } = useAccount();

const label = (key, params) =>
  t(`WHATSAPP_TEMPLATE_MGMT.FORM.${key}`, params || {});

const inboxes = useMapGetter('inboxes/getInboxes');
const cloudInboxes = computed(() =>
  inboxes.value.filter(
    inbox =>
      inbox.channel_type === INBOX_TYPES.WHATSAPP &&
      inbox.provider === 'whatsapp_cloud'
  )
);

const form = ref(emptyForm());
const inboxId = ref('');
// The template being edited, or null when creating (also when duplicating).
const editing = ref(null);
const isLoading = ref(true);
const loadError = ref('');
const isSaving = ref(false);
const showErrors = ref(false);
const submitError = ref('');
const serverErrors = ref({});

const sample = ref(null);
const sampleUrl = ref('');
const sampleError = ref('');
const savedMediaUrl = ref('');
const fileInput = ref(null);

const isAuthentication = computed(
  () => form.value.category === 'AUTHENTICATION'
);
const isApproved = computed(
  () => editing.value?.status?.toUpperCase() === 'APPROVED'
);
const hasMediaHeader = computed(() => isMediaFormat(form.value.header.format));

const inboxOptions = computed(() =>
  cloudInboxes.value.map(({ id, name }) => ({ value: String(id), label: name }))
);
const languageOptions = computed(() => {
  const names = new Intl.DisplayNames([resolvedLocale.value], {
    type: 'language',
  });
  const codes = TEMPLATE_LANGUAGES.includes(form.value.language)
    ? TEMPLATE_LANGUAGES
    : [form.value.language, ...TEMPLATE_LANGUAGES];
  return codes.map(code => {
    const name = names.of(code.replace('_', '-'));
    return {
      value: code,
      label: `${name.charAt(0).toUpperCase()}${name.slice(1)}`,
    };
  });
});

const errorText = ({ key, params } = {}) =>
  key ? label(`ERRORS.${key}`, params) : '';

// Our own check shows after the first try; Meta's answer, until a change.
const errors = computed(() => {
  const own = showErrors.value
    ? validateForm(form.value, {
        sample: sample.value,
        inboxId: inboxId.value,
      })
    : {};
  return {
    ...serverErrors.value,
    ...Object.fromEntries(
      Object.entries(own).map(([field, error]) => [field, errorText(error)])
    ),
  };
});
const messageType = field => (errors.value[field] ? 'error' : 'info');

// A category that Meta would refuse on edit cannot be picked.
const isCategoryLocked = category => {
  if (!editing.value || category === form.value.category) return false;
  return (
    isApproved.value || isAuthentication.value || category === 'AUTHENTICATION'
  );
};

const bodySamples = computed(() => sampleCount(form.value.body.text));
const headerHasSample = computed(() => sampleCount(form.value.header.text) > 0);
const variableText = number => `{{${number}}}`;

const update = (section, changes) => {
  form.value = {
    ...form.value,
    [section]: { ...form.value[section], ...changes },
  };
};
const setBodySample = (index, value) => {
  const examples = [...form.value.body.examples];
  examples[index] = value;
  update('body', { examples });
};

const addHeaderVariable = () =>
  update('header', {
    text: `${form.value.header.text}${variableText(1)}`,
  });

const BODY_ID = 'template-body';
const addBodyVariable = async () => {
  const { text } = form.value.body;
  const field = document.getElementById(BODY_ID);
  const position = field?.selectionStart ?? text.length;
  const variable = nextVariable(text);
  update('body', {
    text: `${text.slice(0, position)}${variable}${text.slice(position)}`,
  });
  await nextTick();
  field?.focus();
  field?.setSelectionRange(
    position + variable.length,
    position + variable.length
  );
};

const clearSample = () => {
  if (sampleUrl.value) URL.revokeObjectURL(sampleUrl.value);
  sample.value = null;
  sampleUrl.value = '';
  sampleError.value = '';
};
const setHeaderFormat = format => {
  if (format === form.value.header.format) return;
  clearSample();
  savedMediaUrl.value = '';
  update('header', { format });
};
const chooseSample = event => {
  const [file] = event.target.files;
  event.target.value = '';
  if (!file) return;

  clearSample();
  const error = sampleFileError(file, form.value.header.format);
  if (error) {
    sampleError.value = errorText(error);
    return;
  }
  sample.value = file;
  sampleUrl.value = URL.createObjectURL(file);
};
const sampleMessage = computed(
  () => sampleError.value || errors.value['header.sample'] || ''
);

watch(
  [form, inboxId, sample],
  () => {
    serverErrors.value = {};
    submitError.value = '';
  },
  { deep: true }
);

const templatesRoute = computed(() => accountScopedRoute('settings_templates'));

const scrollToError = async () => {
  await nextTick();
  document
    .querySelector('[data-field-error], input.error, [data-has-error="true"]')
    ?.scrollIntoView({ behavior: 'smooth', block: 'center' });
};

const save = () => {
  const payload = buildPayload(form.value);
  const file =
    hasMediaHeader.value && !isAuthentication.value ? sample.value : null;
  return editing.value
    ? WhatsappTemplatesAPI.updateTemplate(
        inboxId.value,
        editing.value.id,
        payload,
        file
      )
    : WhatsappTemplatesAPI.createTemplate(inboxId.value, payload, file);
};

const submit = async () => {
  if (isSaving.value) return;

  if (!editing.value) form.value.name = normalizeName(form.value.name);
  await nextTick();
  showErrors.value = true;
  if (Object.keys(errors.value).length) {
    submitError.value = label('FIX_ERRORS');
    scrollToError();
    return;
  }

  isSaving.value = true;
  submitError.value = '';
  try {
    await save();
    useAlert(label('SUCCESS'));
    router.push(templatesRoute.value);
  } catch (error) {
    const message = parseAPIErrorResponse(error);
    submitError.value =
      error?.response && typeof message === 'string' ? message : label('ERROR');
    serverErrors.value = Object.fromEntries(
      (error?.response?.data?.errors || []).map(item => [
        item.field,
        item.message,
      ])
    );
  } finally {
    isSaving.value = false;
  }
};

const fetchTemplate = async (fromInboxId, templateId) => {
  const { data } = await InboxesAPI.getMessageTemplates(fromInboxId);
  return (data.payload || []).find(
    template => String(template.id) === String(templateId)
  );
};

const openTemplate = async (fromInboxId, templateId, { copy }) => {
  const template = await fetchTemplate(fromInboxId, templateId);
  if (!template) {
    loadError.value = label('NOT_FOUND');
    return;
  }
  if (!isSupportedTemplate(template)) {
    loadError.value = t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.UNSUPPORTED');
    return;
  }
  if (!copy && !EDITABLE_STATUSES.includes(template.status?.toUpperCase())) {
    loadError.value = t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.EDIT_LOCKED');
    return;
  }

  form.value = formFromTemplate(template, { copy });
  savedMediaUrl.value = headerMediaUrl(template);
  if (!copy) editing.value = template;
};

const startPermissionTemplate = () => {
  form.value = {
    ...emptyForm(),
    name: label('CALL_PERMISSION_NAME'),
    body: { ...emptyForm().body, text: label('CALL_PERMISSION_BODY') },
    call_permission: true,
  };
};

onMounted(async () => {
  try {
    await store.dispatch('inboxes/get');

    const { params, query } = route;
    const wanted = String(params.inboxId || query.inbox_id || '');
    const known = cloudInboxes.value.some(({ id }) => String(id) === wanted);
    if (known) inboxId.value = wanted;
    else if (cloudInboxes.value.length === 1)
      inboxId.value = String(cloudInboxes.value[0].id);

    if (params.templateId || query.copy) {
      await openTemplate(wanted, params.templateId || query.copy, {
        copy: !params.templateId,
      });
    } else if (query.call_permission) {
      startPermissionTemplate();
    }
  } catch {
    loadError.value = label('LOAD_ERROR');
  } finally {
    isLoading.value = false;
  }
});

onBeforeUnmount(clearSample);
</script>

<template>
  <div class="flex flex-col w-full min-w-0 gap-5 font-inter">
    <header class="flex flex-col items-start gap-1">
      <BackButton
        compact
        :back-url="templatesRoute"
        :button-label="label('BACK')"
      />
      <h1 class="mt-1 text-heading-1 text-n-slate-12">
        {{ label(editing ? 'EDIT_TITLE' : 'NEW_TITLE') }}
      </h1>
      <p class="max-w-3xl mb-0 text-body-main text-n-slate-11">
        {{ label('DESCRIPTION') }}
      </p>
    </header>

    <woot-loading-state v-if="isLoading" :message="label('LOADING')" />
    <p
      v-else-if="loadError || !cloudInboxes.length"
      class="py-10 mb-0 text-base text-center break-words text-n-slate-12"
      data-test-id="template-form-blocked"
    >
      {{ loadError || label('NO_INBOX') }}
    </p>

    <form
      v-else
      class="grid items-start min-w-0 gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]"
      novalidate
      data-test-id="template-form"
      @submit.prevent="submit"
    >
      <div class="flex flex-col min-w-0 gap-6">
        <div
          v-if="editing"
          class="flex flex-col gap-1 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
          data-test-id="template-edit-notice"
        >
          <span>{{ label('EDIT_NOTICE') }}</span>
          <span v-if="isApproved">{{ label('EDIT_APPROVED_NOTICE') }}</span>
        </div>

        <div class="flex flex-col gap-1.5" :data-has-error="!!errors.inbox">
          <label
            for="template-inbox"
            class="mb-0 text-heading-3 text-n-slate-12"
          >
            {{ label('INBOX') }}
          </label>
          <Select
            id="template-inbox"
            v-model="inboxId"
            class="!w-full [&>select]:w-full"
            :options="inboxOptions"
            :placeholder="label('INBOX_PLACEHOLDER')"
            :disabled="!!editing"
            :error="errors.inbox"
          />
          <FieldError :message="errors.inbox" />
        </div>

        <fieldset class="flex flex-col min-w-0 gap-2">
          <legend class="mb-1.5 text-heading-3 text-n-slate-12">
            {{ label('CATEGORY') }}
          </legend>
          <label
            v-for="category in CATEGORIES"
            :key="category"
            class="flex items-start gap-3 p-3 mb-0 border rounded-xl"
            :class="[
              form.category === category
                ? 'border-n-brand bg-n-brand/5'
                : 'border-n-weak',
              isCategoryLocked(category)
                ? 'opacity-50 cursor-not-allowed'
                : 'cursor-pointer',
            ]"
          >
            <input
              v-model="form.category"
              type="radio"
              name="template-category"
              class="mt-0.5 !mb-0 shrink-0"
              :value="category"
              :disabled="isCategoryLocked(category)"
            />
            <span class="flex flex-col min-w-0 gap-0.5">
              <span class="text-sm font-medium text-n-slate-12">
                {{ t(`WHATSAPP_TEMPLATE_MGMT.CATEGORIES.${category}.LABEL`) }}
              </span>
              <span class="text-sm font-normal break-words text-n-slate-11">
                {{ t(`WHATSAPP_TEMPLATE_MGMT.CATEGORIES.${category}.HELP`) }}
              </span>
            </span>
          </label>
          <FieldError :message="errors.category" />
        </fieldset>

        <div class="grid min-w-0 gap-4 sm:grid-cols-2">
          <Input
            id="template-name"
            v-model="form.name"
            :label="label('NAME')"
            :placeholder="label('NAME_PLACEHOLDER')"
            :maxlength="LIMITS.name"
            :disabled="!!editing"
            :message="errors.name || label('NAME_HELP')"
            :message-type="messageType('name')"
            autocomplete="off"
            autocapitalize="none"
            @blur="form.name = normalizeName(form.name)"
          />
          <div class="flex flex-col min-w-0 gap-1.5">
            <label
              for="template-language"
              class="mb-0 text-heading-3 text-n-slate-12"
            >
              {{ label('LANGUAGE') }}
            </label>
            <Select
              id="template-language"
              v-model="form.language"
              class="!w-full [&>select]:w-full [&>select]:h-10"
              :options="languageOptions"
              :disabled="!!editing"
              :error="errors.language"
            />
            <FieldError :message="errors.language" />
          </div>
        </div>

        <template v-if="isAuthentication">
          <p
            class="p-3 mb-0 text-sm break-words rounded-xl bg-n-alpha-2 text-n-slate-12"
          >
            {{ label('AUTH_INFO') }}
          </p>
          <div class="flex items-center justify-between gap-4">
            <span class="min-w-0 text-sm break-words text-n-slate-12">
              {{ label('AUTH_SECURITY') }}
            </span>
            <Switch
              :model-value="form.body.add_security_recommendation"
              @update:model-value="
                update('body', { add_security_recommendation: $event })
              "
            />
          </div>
          <Input
            :model-value="form.footer.code_expiration_minutes"
            :label="`${label('AUTH_EXPIRATION')} · ${label('OPTIONAL')}`"
            inputmode="numeric"
            placeholder="10"
            :message="errors['footer.code_expiration_minutes']"
            :message-type="messageType('footer.code_expiration_minutes')"
            @update:model-value="
              update('footer', { code_expiration_minutes: $event })
            "
          />
        </template>

        <template v-else>
          <section class="flex flex-col min-w-0 gap-3">
            <h2 class="mb-0 text-heading-3 text-n-slate-12">
              {{ label('HEADER') }}
              <span class="font-normal text-n-slate-11">
                {{ `· ${label('OPTIONAL')}` }}
              </span>
            </h2>
            <div class="flex flex-wrap gap-2" role="group">
              <Button
                v-for="format in HEADER_FORMATS"
                :key="format"
                :label="label(`HEADER_FORMATS.${format}`)"
                :color="form.header.format === format ? 'blue' : 'slate'"
                variant="faded"
                size="sm"
                type="button"
                :aria-pressed="form.header.format === format"
                :data-test-id="`template-header-${format}`"
                @click="setHeaderFormat(format)"
              />
            </div>
            <FieldError :message="errors['header.format']" />
            <template v-if="form.header.format === 'TEXT'">
              <Input
                :model-value="form.header.text"
                :label="label('HEADER_TEXT')"
                :maxlength="LIMITS.headerText"
                :message="errors['header.text']"
                :message-type="messageType('header.text')"
                @update:model-value="update('header', { text: $event })"
              />
              <Button
                v-if="!headerHasSample && !form.call_permission"
                link
                sm
                type="button"
                class="self-start"
                icon="i-lucide-plus"
                :label="label('ADD_VARIABLE')"
                @click="addHeaderVariable"
              />
              <Input
                v-if="headerHasSample"
                :model-value="form.header.example"
                :label="label('SAMPLE_OF', { variable: variableText(1) })"
                :maxlength="LIMITS.sample"
                :message="errors['header.examples']"
                :message-type="messageType('header.examples')"
                @update:model-value="update('header', { example: $event })"
              />
            </template>
            <div
              v-else-if="hasMediaHeader"
              class="flex flex-col items-start gap-2 p-3 border rounded-xl border-n-weak"
            >
              <p class="mb-0 text-sm font-medium text-n-slate-12">
                {{ label('SAMPLE') }}
              </p>
              <p class="mb-0 text-sm break-words text-n-slate-11">
                {{ label(`SAMPLE_RULE_${form.header.format}`) }}
                {{ label(savedMediaUrl ? 'SAMPLE_AGAIN' : 'SAMPLE_HELP') }}
              </p>
              <input
                ref="fileInput"
                type="file"
                class="hidden"
                :accept="SAMPLE_RULES[form.header.format].types.join(',')"
                data-test-id="template-sample"
                @change="chooseSample"
              />
              <Button
                icon="i-lucide-upload"
                slate
                faded
                sm
                type="button"
                :label="label(sample ? 'CHANGE_FILE' : 'CHOOSE_FILE')"
                @click="fileInput.click()"
              />
              <span
                v-if="sample"
                class="max-w-full text-sm [overflow-wrap:anywhere] text-n-slate-12"
              >
                {{ sample.name }}
              </span>
              <FieldError :message="sampleMessage" />
            </div>
          </section>

          <section class="flex flex-col min-w-0 gap-3">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <label :for="BODY_ID" class="mb-0 text-heading-3 text-n-slate-12">
                {{ label('BODY') }}
              </label>
              <Button
                link
                sm
                type="button"
                icon="i-lucide-plus"
                :label="label('ADD_VARIABLE')"
                data-test-id="template-add-variable"
                @click="addBodyVariable"
              />
            </div>
            <div>
              <TextArea
                :id="BODY_ID"
                :model-value="form.body.text"
                :placeholder="label('BODY_PLACEHOLDER')"
                :max-length="LIMITS.body"
                show-character-count
                auto-height
                min-height="7rem"
                max-height="20rem"
                :message-type="messageType('body.text')"
                @update:model-value="update('body', { text: $event })"
              />
              <FieldError :message="errors['body.text']" />
              <p class="mt-1 mb-0 text-sm break-words text-n-slate-11">
                {{ label('BODY_HELP') }}
              </p>
            </div>
            <div
              v-if="bodySamples"
              class="flex flex-col gap-3 p-3 border rounded-xl border-n-weak"
              data-test-id="template-body-samples"
            >
              <div>
                <p class="mb-0 text-sm font-medium text-n-slate-12">
                  {{ label('SAMPLES') }}
                </p>
                <p class="mb-0 text-sm break-words text-n-slate-11">
                  {{ label('SAMPLES_HELP') }}
                </p>
              </div>
              <Input
                v-for="number in bodySamples"
                :key="number"
                :model-value="form.body.examples[number - 1] || ''"
                :label="label('SAMPLE_OF', { variable: variableText(number) })"
                :maxlength="LIMITS.sample"
                :message-type="
                  errors['body.examples'] && !form.body.examples[number - 1]
                    ? 'error'
                    : 'info'
                "
                @update:model-value="setBodySample(number - 1, $event)"
              />
              <FieldError :message="errors['body.examples']" />
            </div>
          </section>

          <Input
            :model-value="form.footer.text"
            :label="`${label('FOOTER')} · ${label('OPTIONAL')}`"
            :placeholder="label('FOOTER_PLACEHOLDER')"
            :maxlength="LIMITS.footer"
            :message="errors['footer.text']"
            :message-type="messageType('footer.text')"
            @update:model-value="update('footer', { text: $event })"
          />

          <section class="flex flex-col min-w-0 gap-3">
            <div>
              <h2 class="mb-0 text-heading-3 text-n-slate-12">
                {{ label('BUTTONS') }}
                <span class="font-normal text-n-slate-11">
                  {{ `· ${label('OPTIONAL')}` }}
                </span>
              </h2>
              <p class="mb-0 text-sm break-words text-n-slate-11">
                {{ label('BUTTONS_HELP') }}
              </p>
            </div>
            <TemplateButtonsEditor v-model:form="form" :errors="errors" />
          </section>
        </template>
      </div>

      <aside class="flex flex-col min-w-0 gap-2 lg:sticky lg:top-4">
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ label('PREVIEW') }}
        </h2>
        <WhatsappTemplateBubble
          :form="form"
          :media-url="sampleUrl || savedMediaUrl"
          :media-name="sample?.name"
        />
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.NOTE') }}
        </p>
        <p
          v-if="submitError"
          class="p-3 mt-2 mb-0 text-sm break-words rounded-lg bg-n-ruby-3 text-n-ruby-11"
          role="alert"
          data-test-id="template-submit-error"
        >
          {{ submitError }}
        </p>
        <Button
          type="submit"
          class="w-full mt-2"
          :label="label('SUBMIT')"
          :is-loading="isSaving"
          :disabled="isSaving"
          data-test-id="template-submit"
        />
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ label('SUBMIT_HELP') }}
        </p>
      </aside>
    </form>
  </div>
</template>
