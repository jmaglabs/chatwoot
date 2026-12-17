<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import WhatsappFlowStatusBadge from './WhatsappFlowStatusBadge.vue';
import {
  CUSTOM_ATTRIBUTE_PREFIX,
  DONT_COPY,
  mappingFormFromFlow,
  mappingPayload,
} from './helpers';

// One Flow of the inbox: status, screens, Meta validation errors and which
// answers are copied to the contact.
const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
  flow: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['back', 'saved', 'preview']);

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

const screens = computed(() => props.flow.screens || []);
const validationErrors = computed(() => props.flow.validation_errors || []);

const save = async () => {
  isSaving.value = true;
  try {
    const { data } = await WhatsappFlowsAPI.updateContactMapping(
      props.inboxId,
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
      </div>
      <NextButton
        faded
        slate
        sm
        icon="i-lucide-eye"
        :label="t('WHATSAPP_FLOWS.SETTINGS.PREVIEW')"
        @click="emit('preview', flow)"
      />
    </div>

    <div
      v-if="validationErrors.length"
      class="flex flex-col gap-1 rounded-xl bg-n-amber-3 p-4"
      data-test-id="flow-validation-errors"
    >
      <p class="text-sm font-medium text-n-amber-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.VALIDATION_ERRORS') }}
      </p>
      <p
        v-for="(error, index) in validationErrors"
        :key="index"
        class="text-sm text-n-amber-11"
      >
        {{ error.message || error.error }}
      </p>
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
        <div class="grid grid-cols-2 gap-3 text-xs font-medium text-n-slate-11">
          <span>{{ t('WHATSAPP_FLOWS.DETAIL.MAPPING_FIELD') }}</span>
          <span>{{ t('WHATSAPP_FLOWS.DETAIL.MAPPING_TARGET') }}</span>
        </div>
        <div
          v-for="field in fields"
          :key="field.key"
          class="grid grid-cols-2 items-center gap-3"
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
  </div>
</template>
