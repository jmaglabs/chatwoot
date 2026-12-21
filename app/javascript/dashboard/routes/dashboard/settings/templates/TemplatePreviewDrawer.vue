<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import {
  TemplateNormalizer,
  TemplatePreview,
} from 'dashboard/components-next/template-preview';
import { PLATFORMS } from 'dashboard/services/TemplateConstants';
import WhatsappTemplateBubble from './components/WhatsappTemplateBubble.vue';
import {
  EDITABLE_STATUSES,
  formFromTemplate,
  headerMediaUrl,
  isSupportedTemplate,
} from './templateForm';
import {
  cloudInboxOf,
  formatTemplateLanguage,
  META_TEMPLATE_MANAGER_URL,
  templateCategoryLabel,
  templateRejectionText,
  templateStatusClasses,
  templateStatusLabel,
  templateTypeKey,
  TWILIO_TEMPLATE_MANAGER_URL,
} from './templateUtils';

const props = defineProps({
  template: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits(['edit', 'duplicate', 'delete']);

const { t } = useI18n();

const panelRef = ref(null);

const platform = computed(() => props.template?.platform || PLATFORMS.WHATSAPP);
const normalizedTemplate = computed(() =>
  props.template
    ? TemplateNormalizer.normalize(props.template, platform.value)
    : null
);
const variables = computed(() => normalizedTemplate.value?.variables || {});
const managementUrl = computed(() => {
  if (platform.value === PLATFORMS.TWILIO) {
    return TWILIO_TEMPLATE_MANAGER_URL;
  }

  return props.template?.inboxes?.some(
    inbox => inbox.provider === 'whatsapp_cloud'
  )
    ? META_TEMPLATE_MANAGER_URL
    : null;
});
const managementLabel = computed(() =>
  platform.value === PLATFORMS.TWILIO
    ? t('WHATSAPP_TEMPLATE_MGMT.MANAGE_IN_TWILIO')
    : t('WHATSAPP_TEMPLATE_MGMT.MANAGE_IN_META')
);
const statusLabel = computed(() =>
  templateStatusLabel(t, props.template?.status)
);
const rejection = computed(() => templateRejectionText(t, props.template));

// Edit, duplicate and delete go through Meta's API, so only for Cloud inboxes.
const isCloud = computed(() => Boolean(cloudInboxOf(props.template)));
const isSupported = computed(
  () =>
    platform.value === PLATFORMS.WHATSAPP && isSupportedTemplate(props.template)
);
const canEdit = computed(
  () =>
    isSupported.value &&
    EDITABLE_STATUSES.includes(props.template.status?.toUpperCase())
);
const actionsHint = computed(() => {
  if (!isSupported.value)
    return t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.UNSUPPORTED');
  return canEdit.value ? '' : t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.EDIT_LOCKED');
});
const open = () => panelRef.value?.open();
const close = () => panelRef.value?.close();

defineExpose({ open, close });
</script>

<template>
  <SidePanel ref="panelRef" width="md" :title="template?.name">
    <template #header>
      <div class="min-w-0">
        <h3
          class="text-base font-medium [overflow-wrap:anywhere] text-n-slate-12"
        >
          {{ template?.name }}
        </h3>
        <p class="mt-1 mb-0 text-sm text-n-slate-11">
          {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.DESCRIPTION') }}
        </p>
      </div>
    </template>
    <div v-if="template" class="flex flex-col gap-6">
      <WhatsappTemplateBubble
        v-if="isSupported"
        class="flex justify-center"
        :form="formFromTemplate(template)"
        :media-url="headerMediaUrl(template)"
      />
      <div
        v-else
        class="flex items-center justify-center px-6 py-10 border rounded-xl min-h-80 border-n-weak bg-n-alpha-1"
      >
        <TemplatePreview
          :template="template"
          :variables="variables"
          :platform="platform"
        />
      </div>

      <div
        v-if="rejection"
        class="flex flex-col gap-1 p-3 text-sm rounded-xl bg-n-ruby-3 text-n-ruby-11"
        data-test-id="template-rejection"
      >
        <span class="font-medium">
          {{ $t('WHATSAPP_TEMPLATE_MGMT.REJECTION.TITLE') }}
        </span>
        <span>{{ rejection }}</span>
        <span v-if="canEdit && isCloud">
          {{ $t('WHATSAPP_TEMPLATE_MGMT.REJECTION.NEXT_STEP') }}
        </span>
      </div>

      <div>
        <h3 class="text-sm font-medium text-n-slate-12">
          {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.DETAILS') }}
        </h3>
        <dl class="grid grid-cols-[8rem_1fr] gap-x-4 gap-y-3 mt-4 text-sm">
          <dt class="text-n-slate-10">
            {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.STATUS') }}
          </dt>
          <dd>
            <span
              class="inline-flex px-2 py-0.5 text-xs font-medium rounded-md"
              :class="templateStatusClasses(template.status)"
            >
              {{ statusLabel }}
            </span>
          </dd>
          <dt class="text-n-slate-10">
            {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.TYPE') }}
          </dt>
          <dd class="text-n-slate-12">
            {{
              $t(`WHATSAPP_TEMPLATE_MGMT.TYPES.${templateTypeKey(template)}`)
            }}
          </dd>
          <dt class="text-n-slate-10">
            {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.CATEGORY') }}
          </dt>
          <dd class="text-n-slate-12">
            {{ templateCategoryLabel(t, template.category) }}
          </dd>
          <dt class="text-n-slate-10">
            {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.LANGUAGE') }}
          </dt>
          <dd class="text-n-slate-12">
            {{ formatTemplateLanguage(template.language) }}
          </dd>
          <dt class="text-n-slate-10">
            {{ $t('WHATSAPP_TEMPLATE_MGMT.PREVIEW.INBOXES') }}
          </dt>
          <dd class="min-w-0 break-words text-n-slate-12">
            {{ template.inboxNames }}
          </dd>
        </dl>
      </div>
    </div>

    <template v-if="managementUrl" #footer>
      <div v-if="isCloud" class="flex flex-col gap-2 mb-2">
        <p
          v-if="actionsHint"
          class="mb-0 text-sm break-words text-n-slate-11"
          data-test-id="template-actions-hint"
        >
          {{ actionsHint }}
        </p>
        <div class="flex flex-wrap gap-2">
          <Button
            v-if="canEdit"
            class="grow"
            faded
            slate
            icon="i-lucide-pencil"
            :label="$t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.EDIT')"
            data-test-id="template-edit"
            @click="emit('edit', template)"
          />
          <Button
            v-if="isSupported"
            class="grow"
            faded
            slate
            icon="i-lucide-copy"
            :label="$t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.DUPLICATE')"
            data-test-id="template-duplicate"
            @click="emit('duplicate', template)"
          />
          <Button
            class="grow"
            faded
            ruby
            icon="i-lucide-trash-2"
            :label="$t('WHATSAPP_TEMPLATE_MGMT.ACTIONS.DELETE')"
            data-test-id="template-delete"
            @click="emit('delete', template)"
          />
        </div>
      </div>
      <a :href="managementUrl" target="_blank" rel="noopener noreferrer">
        <Button
          class="w-full"
          :variant="isCloud ? 'faded' : 'solid'"
          :color="isCloud ? 'slate' : 'blue'"
          :label="managementLabel"
          icon="i-lucide-external-link"
          trailing-icon
        />
      </a>
    </template>
  </SidePanel>
</template>
