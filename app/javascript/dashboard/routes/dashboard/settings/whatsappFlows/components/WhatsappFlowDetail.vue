<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import WhatsappFlowStatusBadge from './WhatsappFlowStatusBadge.vue';
import WhatsappFlowJsonEditor from './WhatsappFlowJsonEditor.vue';
import { useFlowActions } from './useFlowActions';
import { explainMetaError } from './builder/metaErrors';
import {
  CUSTOM_ATTRIBUTE_PREFIX,
  DEPRECATABLE_STATUSES,
  DONT_COPY,
  errorLocation,
  errorPaths,
  mappingFormFromFlow,
  mappingPayload,
  safePreviewUrl,
} from './helpers';

// One Flow (of any Cloud inbox of the account): preview, status, screens, Meta validation errors,
// Flow JSON of drafts, publish / deprecate / delete (each confirmed first,
// publish and deprecate cannot be undone on Meta) and which answers are
// copied to the contact.
const props = defineProps({
  flow: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['back', 'saved', 'deleted', 'edit']);

const { t } = useI18n();
const store = useStore();
const isSaving = ref(false);
const form = ref(mappingFormFromFlow(props.flow));

watch(
  () => props.flow,
  flow => {
    form.value = mappingFormFromFlow(flow);
  }
);

const attributesByModel = useMapGetter('attributes/getAttributesByModel');
const contactAttributes = computed(
  () => attributesByModel.value('contact_attribute') || []
);

const targetGroups = computed(() => {
  const groups = [
    {
      label: t('WHATSAPP_FLOWS.DETAIL.CONTACT_FIELDS'),
      options: [
        { value: DONT_COPY, label: t('WHATSAPP_FLOWS.DETAIL.DONT_COPY') },
        { value: 'name', label: t('WHATSAPP_FLOWS.DETAIL.TARGET_NAME') },
        { value: 'email', label: t('WHATSAPP_FLOWS.DETAIL.TARGET_EMAIL') },
        { value: 'phone', label: t('WHATSAPP_FLOWS.DETAIL.TARGET_PHONE') },
      ],
    },
  ];
  if (contactAttributes.value.length) {
    groups.push({
      label: t('WHATSAPP_FLOWS.DETAIL.CUSTOM_ATTRIBUTES'),
      options: contactAttributes.value.map(attribute => ({
        value: `${CUSTOM_ATTRIBUTE_PREFIX}${attribute.attribute_key}`,
        label: attribute.attribute_display_name,
      })),
    });
  }
  return groups;
});

const fields = computed(() =>
  Object.keys(form.value).map(field => ({
    key: field,
    label: props.flow.field_labels?.[field] || field,
  }))
);

// Where message templates (with a Flow button) are created.
const TEMPLATES_URL =
  'https://business.facebook.com/wa/manage/message-templates/';

const sendWays = computed(() => [
  {
    id: 'conversation',
    icon: 'i-lucide-message-circle',
    title: t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.CONVERSATION_TITLE'),
    body: t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.CONVERSATION_BODY'),
  },
  {
    id: 'template',
    icon: 'i-lucide-megaphone',
    title: t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.TEMPLATE_TITLE'),
    body: t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.TEMPLATE_BODY'),
    link: TEMPLATES_URL,
  },
]);

const screens = computed(() => props.flow.screens || []);
const validationErrors = computed(() => props.flow.validation_errors || []);

const isDraft = computed(() => props.flow.status === 'DRAFT');
const canDeprecate = computed(() =>
  DEPRECATABLE_STATUSES.includes(props.flow.status)
);

// Plain-language version of each Meta error; the original stays as detail.
const friendlyErrors = computed(() =>
  validationErrors.value.map(error => {
    const info = explainMetaError(error, screens.value);
    const parts = [];
    if (info.page) {
      parts.push(
        info.pageTitle
          ? t('WHATSAPP_FLOWS.DETAIL.META.PAGE_TITLED', info)
          : t('WHATSAPP_FLOWS.DETAIL.META.PAGE', info)
      );
    }
    if (info.item) parts.push(t('WHATSAPP_FLOWS.DETAIL.META.ITEM', info));
    if (info.property) {
      parts.push(t(`WHATSAPP_FLOWS.DETAIL.META.PROPERTIES.${info.property}`));
    }
    return {
      error,
      where: parts.join(' · '),
      message: t(`WHATSAPP_FLOWS.DETAIL.META.KINDS.${info.kind}`),
    };
  })
);

const locationText = error => {
  const location = errorLocation(error);
  if (!location) return '';
  return location.column != null
    ? t('WHATSAPP_FLOWS.DETAIL.LOCATION', location)
    : t('WHATSAPP_FLOWS.DETAIL.LOCATION_LINE', location);
};

// Preview inside the page (430 x 800, as Meta suggests).
const previewUrl = ref(null);
const previewKey = ref(0);
const isPreviewLoading = ref(false);
const previewMessage = ref('');

const loadPreview = async () => {
  isPreviewLoading.value = true;
  previewMessage.value = '';
  try {
    const { data } = await WhatsappFlowsAPI.preview(
      props.flow.inbox_id,
      props.flow.id
    );
    previewUrl.value = safePreviewUrl(data?.preview_url);
    previewKey.value += 1;
    if (!previewUrl.value) {
      previewMessage.value = t('WHATSAPP_FLOWS.SETTINGS.PREVIEW_UNAVAILABLE');
    }
  } catch (error) {
    previewUrl.value = null;
    previewMessage.value =
      error?.response?.data?.error ||
      t('WHATSAPP_FLOWS.SETTINGS.PREVIEW_ERROR');
  } finally {
    isPreviewLoading.value = false;
  }
};

const { confirmDialog, isActing, pendingTexts, askAction, runAction } =
  useFlowActions({
    onSaved: data => emit('saved', data),
    onDeleted: flow => emit('deleted', flow),
  });

const onJsonSaved = data => {
  emit('saved', data);
  loadPreview();
};

const save = async () => {
  isSaving.value = true;
  try {
    const { data } = await WhatsappFlowsAPI.updateContactMapping(
      props.flow.inbox_id,
      props.flow.id,
      mappingPayload(form.value)
    );
    emit('saved', data);
    useAlert(t('WHATSAPP_FLOWS.DETAIL.SAVE_SUCCESS'));
  } catch (error) {
    useAlert(
      error?.response?.data?.message ||
        error?.response?.data?.error ||
        t('WHATSAPP_FLOWS.DETAIL.SAVE_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

onMounted(() => {
  if (!contactAttributes.value.length) store.dispatch('attributes/get');
  loadPreview();
});
</script>

<template>
  <div class="flex flex-col gap-6">
    <div>
      <NextButton
        link
        slate
        sm
        icon="i-lucide-arrow-left"
        :label="t('WHATSAPP_FLOWS.DETAIL.BACK')"
        data-test-id="flow-back"
        @click="emit('back')"
      />
    </div>

    <div class="flex flex-wrap items-start justify-between gap-4">
      <div class="flex flex-col gap-1">
        <div class="flex items-center gap-2">
          <h3 class="text-base font-medium text-n-slate-12">
            {{ flow.name }}
          </h3>
          <WhatsappFlowStatusBadge :status="flow.status" />
        </div>
        <p class="text-xs text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.DETAIL.FLOW_ID', { id: flow.flow_id }) }}
        </p>
        <p
          v-if="flow.inbox_name"
          class="break-words text-xs text-n-slate-11"
          data-test-id="flow-detail-inbox"
        >
          {{ t('WHATSAPP_FLOWS.DETAIL.INBOX', { name: flow.inbox_name }) }}
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <NextButton
          v-if="isDraft"
          sm
          icon="i-lucide-pencil"
          :label="t('WHATSAPP_FLOWS.BUILDER.EDIT')"
          data-test-id="flow-edit"
          @click="emit('edit')"
        />
        <NextButton
          v-if="isDraft"
          faded
          sm
          icon="i-lucide-send"
          :label="t('WHATSAPP_FLOWS.ACTIONS.PUBLISH')"
          :disabled="validationErrors.length > 0"
          :title="
            validationErrors.length
              ? t('WHATSAPP_FLOWS.ACTIONS.PUBLISH_BLOCKED')
              : undefined
          "
          data-test-id="flow-publish"
          @click="askAction('publish', flow)"
        />
        <NextButton
          v-if="isDraft"
          faded
          ruby
          sm
          icon="i-lucide-trash-2"
          :label="t('WHATSAPP_FLOWS.ACTIONS.DELETE')"
          data-test-id="flow-delete"
          @click="askAction('delete', flow)"
        />
        <NextButton
          v-if="canDeprecate"
          faded
          ruby
          sm
          icon="i-lucide-archive"
          :label="t('WHATSAPP_FLOWS.ACTIONS.DEPRECATE')"
          data-test-id="flow-deprecate"
          @click="askAction('deprecate', flow)"
        />
      </div>
    </div>
    <p v-if="!isDraft" class="-mt-4 text-sm text-n-slate-11">
      {{ t('WHATSAPP_FLOWS.ACTIONS.PUBLISHED_HINT') }}
    </p>
    <p
      v-if="isDraft && validationErrors.length"
      class="-mt-4 text-sm text-n-amber-11"
    >
      {{ t('WHATSAPP_FLOWS.ACTIONS.PUBLISH_BLOCKED') }}
    </p>

    <div
      v-if="validationErrors.length"
      class="flex flex-col gap-1 rounded-xl bg-n-amber-3 p-4"
      data-test-id="flow-validation-errors"
    >
      <p class="text-sm font-medium text-n-amber-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.VALIDATION_ERRORS') }}
      </p>
      <p v-if="isDraft" class="text-sm text-n-amber-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.META.FIX_HINT') }}
      </p>
      <div
        v-for="(item, index) in friendlyErrors"
        :key="index"
        class="flex flex-col gap-0.5 text-sm text-n-amber-11"
        data-test-id="flow-validation-error"
      >
        <span class="break-words">
          <strong v-if="item.where" class="font-medium">
            {{ item.where }}:
          </strong>
          {{ item.message }}
        </span>
        <details class="text-xs" data-test-id="flow-validation-error-detail">
          <summary class="cursor-pointer">
            {{ t('WHATSAPP_FLOWS.DETAIL.META.TECHNICAL') }}
          </summary>
          <span class="block break-words">
            <template v-if="locationText(item.error)">
              {{ locationText(item.error) }}:
            </template>
            {{ item.error.message || item.error.error }}
          </span>
          <code
            v-for="path in errorPaths(item.error)"
            :key="path"
            class="block break-all"
          >
            {{ path }}
          </code>
        </details>
      </div>
    </div>

    <details
      v-if="isDraft"
      class="group rounded-xl border border-n-weak"
      data-test-id="flow-advanced"
    >
      <summary
        class="flex cursor-pointer list-none items-center gap-2 p-4 text-sm font-medium text-n-slate-12 [&::-webkit-details-marker]:hidden"
      >
        <span
          class="i-lucide-chevron-right size-4 flex-shrink-0 text-n-slate-11 transition-transform group-open:rotate-90"
        />
        <span class="min-w-0 flex-1">
          {{ t('WHATSAPP_FLOWS.BUILDER.ADVANCED') }}
        </span>
      </summary>
      <div class="flex flex-col gap-3 px-4 pb-4">
        <p class="text-sm text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.ADVANCED_HINT') }}
        </p>
        <WhatsappFlowJsonEditor
          :inbox-id="flow.inbox_id"
          :flow-id="flow.id"
          @saved="onJsonSaved"
        />
      </div>
    </details>

    <div class="flex flex-col gap-3 rounded-xl border border-n-weak p-4">
      <div class="flex flex-wrap items-center justify-between gap-2">
        <div class="flex flex-col gap-1">
          <h4 class="text-sm font-medium text-n-slate-12">
            {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_TITLE') }}
          </h4>
          <p class="text-xs text-n-slate-11">
            {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_HINT') }}
          </p>
        </div>
        <div class="flex items-center gap-3">
          <a
            v-if="previewUrl"
            :href="previewUrl"
            target="_blank"
            rel="noopener noreferrer"
            class="text-sm font-medium text-n-blue-11 hover:underline"
          >
            {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_OPEN') }}
          </a>
          <NextButton
            faded
            slate
            sm
            icon="i-lucide-refresh-ccw"
            :label="t('WHATSAPP_FLOWS.DETAIL.PREVIEW_RELOAD')"
            :is-loading="isPreviewLoading"
            data-test-id="flow-preview-reload"
            @click="loadPreview"
          />
        </div>
      </div>
      <p v-if="isPreviewLoading && !previewUrl" class="text-sm text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_LOADING') }}
      </p>
      <p v-else-if="previewMessage" class="text-sm text-n-slate-11">
        {{ previewMessage }}
      </p>
      <iframe
        v-if="previewUrl"
        :key="previewKey"
        :src="previewUrl"
        :title="t('WHATSAPP_FLOWS.DETAIL.PREVIEW_TITLE')"
        width="430"
        height="800"
        sandbox="allow-scripts allow-same-origin allow-forms allow-popups"
        referrerpolicy="no-referrer"
        class="max-w-full rounded-xl border border-n-weak"
        data-test-id="flow-preview-frame"
      />
    </div>

    <div class="flex flex-col gap-2 rounded-xl border border-n-weak p-4">
      <h4 class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.DETAIL.SCREENS') }}
      </h4>
      <p v-if="!screens.length" class="text-sm text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.NO_SCREENS') }}
      </p>
      <ul v-else class="flex flex-wrap gap-2">
        <li
          v-for="screen in screens"
          :key="screen.id"
          class="px-2 py-1 text-xs rounded-md bg-n-alpha-2 text-n-slate-12"
        >
          {{ screen.title || screen.id }}
          <span v-if="screen.title" class="text-n-slate-11">
            ({{ screen.id }})
          </span>
        </li>
      </ul>
    </div>

    <div class="flex flex-col gap-4 rounded-xl border border-n-weak p-4">
      <div class="flex flex-col gap-1">
        <h4 class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.DETAIL.MAPPING_TITLE') }}
        </h4>
        <p class="text-sm text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.DETAIL.MAPPING_DESCRIPTION') }}
        </p>
      </div>
      <p v-if="!fields.length" class="text-sm text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.NO_FIELDS') }}
      </p>
      <template v-else>
        <div
          class="hidden gap-3 text-xs font-medium text-n-slate-11 sm:grid sm:grid-cols-2"
        >
          <span>{{ t('WHATSAPP_FLOWS.DETAIL.MAPPING_FIELD') }}</span>
          <span>{{ t('WHATSAPP_FLOWS.DETAIL.MAPPING_TARGET') }}</span>
        </div>
        <div
          v-for="field in fields"
          :key="field.key"
          class="grid grid-cols-1 items-center gap-1 sm:grid-cols-2 sm:gap-3"
          data-test-id="flow-mapping-row"
        >
          <div class="flex flex-col">
            <span class="text-sm text-n-slate-12">{{ field.label }}</span>
            <span
              v-if="field.label !== field.key"
              class="text-xs text-n-slate-11"
            >
              {{ field.key }}
            </span>
          </div>
          <Select
            v-model="form[field.key]"
            :groups="targetGroups"
            :placeholder="t('WHATSAPP_FLOWS.DETAIL.MAPPING_PLACEHOLDER')"
            :aria-label="field.label"
          />
        </div>
        <div>
          <NextButton
            :label="t('WHATSAPP_FLOWS.DETAIL.SAVE')"
            :is-loading="isSaving"
            :disabled="isSaving"
            data-test-id="flow-save"
            @click="save"
          />
        </div>
      </template>
    </div>

    <p class="text-sm text-n-slate-11">
      {{ t('WHATSAPP_FLOWS.DETAIL.LEAD_HINT') }}
    </p>

    <div
      class="flex flex-col gap-3 rounded-xl border border-n-weak p-4"
      data-test-id="flow-send-help"
    >
      <div class="flex flex-col gap-1">
        <h4 class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.TITLE') }}
        </h4>
        <p v-if="isDraft" class="text-sm text-n-amber-11">
          {{ t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.PUBLISH_FIRST') }}
        </p>
      </div>
      <div class="grid gap-3 sm:grid-cols-2">
        <div
          v-for="way in sendWays"
          :key="way.id"
          class="flex min-w-0 gap-3 rounded-lg bg-n-alpha-1 p-3"
          :data-test-id="`flow-send-help-${way.id}`"
        >
          <Icon
            :icon="way.icon"
            class="mt-0.5 size-4 flex-shrink-0 text-n-slate-11"
          />
          <div class="flex min-w-0 flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12 break-words">
              {{ way.title }}
            </span>
            <span class="text-sm text-n-slate-11 break-words">
              {{ way.body }}
            </span>
            <a
              v-if="way.link"
              :href="way.link"
              target="_blank"
              rel="noopener noreferrer"
              class="text-sm text-n-blue-11 hover:underline break-words"
            >
              {{ t('WHATSAPP_FLOWS.DETAIL.HOW_TO_SEND.TEMPLATE_LINK') }}
            </a>
          </div>
        </div>
      </div>
    </div>

    <Dialog
      ref="confirmDialog"
      type="alert"
      :title="pendingTexts.title"
      :description="pendingTexts.body"
      :confirm-button-label="pendingTexts.confirm"
      :is-loading="isActing"
      @confirm="runAction"
    />
  </div>
</template>
