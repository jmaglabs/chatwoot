<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import FlowBuilder from './builder/FlowBuilder.vue';
import { newFlowModel } from './builder/blocks';
import { saveFlowModel } from './builder/save';
import { FLOW_CATEGORIES } from './helpers';

// New Flow (own view): number (Cloud inbox), name, categories and, optionally,
// a Flow of the same number to copy. It is created as a draft on Meta; nothing
// comes pre-selected. Without a copy, the pages are built in the visual editor
// and their Flow JSON is sent right after the draft is created.
const props = defineProps({
  inboxes: {
    type: Array,
    default: () => [],
  },
  flows: {
    type: Array,
    default: () => [],
  },
});

const emit = defineEmits(['back', 'created']);

const { t } = useI18n();
const inboxId = ref('');
const name = ref('');
const categories = ref([]);
const cloneFlowId = ref('');
const isSaving = ref(false);
const errorMessage = ref('');
const builder = ref(null);
const showErrors = ref(false);
const currentModel = ref(null);
const initialModel = newFlowModel({
  title: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.PAGE_TITLE', { number: 1 }),
  footerLabel: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_SUBMIT'),
});

const categoryOptions = computed(() =>
  FLOW_CATEGORIES.map(value => ({
    value,
    label: t(`WHATSAPP_FLOWS.CATEGORIES.${value}`),
  }))
);

const inboxLabel = inbox =>
  inbox.phone_number ? `${inbox.name} · ${inbox.phone_number}` : inbox.name;

const inboxOptions = computed(() =>
  props.inboxes.map(inbox => ({ value: inbox.id, label: inboxLabel(inbox) }))
);

const NO_CLONE = '__none__';

// Meta copies a Flow only inside the same WhatsApp account (number).
const inboxFlows = computed(() =>
  props.flows.filter(flow => flow.inbox_id === inboxId.value)
);

const cloneOptions = computed(() => [
  { value: NO_CLONE, label: t('WHATSAPP_FLOWS.CREATE.CLONE_NONE') },
  ...inboxFlows.value.map(flow => ({ value: flow.id, label: flow.name })),
]);

const isCloning = computed(
  () => cloneFlowId.value !== '' && cloneFlowId.value !== NO_CLONE
);

watch(inboxId, () => {
  cloneFlowId.value = '';
});

const canSubmit = computed(
  () =>
    inboxId.value !== '' &&
    name.value.trim().length > 0 &&
    categories.value.length > 0
);

const toggleCategory = (value, checked) => {
  categories.value = checked
    ? [...categories.value, value]
    : categories.value.filter(category => category !== value);
};

const submit = async () => {
  if (!canSubmit.value) return;
  if (!isCloning.value) {
    showErrors.value = true;
    if (builder.value?.issues?.length) {
      builder.value.focusFirstIssue();
      return;
    }
  }
  isSaving.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WhatsappFlowsAPI.create(inboxId.value, {
      name: name.value.trim(),
      categories: categories.value,
      cloneFlowId: isCloning.value ? cloneFlowId.value : '',
    });
    if (isCloning.value) {
      useAlert(t('WHATSAPP_FLOWS.CREATE.SUCCESS'));
      emit('created', data);
      return;
    }
    // The draft exists now; a failure here keeps it, without pages.
    let flow = data;
    try {
      flow = await saveFlowModel(inboxId.value, data.id, currentModel.value);
      useAlert(t('WHATSAPP_FLOWS.CREATE.SUCCESS'));
    } catch (error) {
      useAlert(t('WHATSAPP_FLOWS.BUILDER.SAVE_AFTER_CREATE_ERROR'));
    }
    emit('created', flow);
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.error || t('WHATSAPP_FLOWS.CREATE.ERROR');
  } finally {
    isSaving.value = false;
  }
};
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
        data-test-id="flow-create-back"
        @click="emit('back')"
      />
    </div>
    <div class="flex flex-col gap-1 max-w-2xl">
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.CREATE.TITLE') }}
      </h3>
      <p class="text-sm text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.CREATE.DESCRIPTION') }}
      </p>
    </div>

    <div class="flex flex-col gap-1 max-w-2xl">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.CREATE.INBOX') }}
      </span>
      <Select
        v-model="inboxId"
        :options="inboxOptions"
        :placeholder="t('WHATSAPP_FLOWS.CREATE.INBOX_PLACEHOLDER')"
        :aria-label="t('WHATSAPP_FLOWS.CREATE.INBOX')"
        class="max-w-full [&>select]:max-w-full"
        data-test-id="flow-create-inbox"
      />
    </div>

    <label class="flex flex-col gap-1 max-w-2xl">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.CREATE.NAME') }}
      </span>
      <input
        v-model="name"
        type="text"
        maxlength="200"
        :placeholder="t('WHATSAPP_FLOWS.CREATE.NAME_PLACEHOLDER')"
        class="!mb-0 rounded-lg border-0 bg-n-surface-1 px-3 py-2 text-sm outline outline-1 -outline-offset-1 outline-n-weak focus:outline-n-blue-9"
        data-test-id="flow-create-name"
      />
    </label>

    <fieldset class="flex flex-col gap-2 max-w-2xl">
      <legend class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.CREATE.CATEGORIES') }}
      </legend>
      <p class="text-xs text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.CREATE.CATEGORIES_HINT') }}
      </p>
      <div class="grid grid-cols-1 sm:grid-cols-2 gap-2">
        <label
          v-for="option in categoryOptions"
          :key="option.value"
          class="flex items-center gap-2 text-sm text-n-slate-12 cursor-pointer"
          data-test-id="flow-create-category"
        >
          <Checkbox
            :model-value="categories.includes(option.value)"
            @update:model-value="
              checked => toggleCategory(option.value, checked)
            "
          />
          {{ option.label }}
        </label>
      </div>
    </fieldset>

    <div v-if="inboxFlows.length" class="flex flex-col gap-1 max-w-2xl">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.CREATE.CLONE') }}
      </span>
      <Select
        v-model="cloneFlowId"
        :options="cloneOptions"
        :placeholder="t('WHATSAPP_FLOWS.CREATE.CLONE_PLACEHOLDER')"
        :aria-label="t('WHATSAPP_FLOWS.CREATE.CLONE')"
        class="max-w-full [&>select]:max-w-full"
        data-test-id="flow-create-clone"
      />
    </div>

    <div v-if="!isCloning" class="flex flex-col gap-3">
      <div class="flex flex-col gap-1">
        <h4 class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.BUILDER.TITLE') }}
        </h4>
        <p class="text-sm text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.DESCRIPTION') }}
        </p>
      </div>
      <FlowBuilder
        ref="builder"
        :initial-model="initialModel"
        :show-errors="showErrors"
        @change="value => (currentModel = value)"
      />
    </div>

    <p
      v-if="errorMessage"
      class="text-sm text-n-ruby-11"
      data-test-id="flow-create-error"
    >
      {{ errorMessage }}
    </p>

    <div class="flex gap-2">
      <NextButton
        :label="t('WHATSAPP_FLOWS.CREATE.SUBMIT')"
        :is-loading="isSaving"
        :disabled="!canSubmit || isSaving"
        data-test-id="flow-create-submit"
        @click="submit"
      />
      <NextButton
        faded
        slate
        :label="t('WHATSAPP_FLOWS.CREATE.CANCEL')"
        @click="emit('back')"
      />
    </div>
  </div>
</template>
