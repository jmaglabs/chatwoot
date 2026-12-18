<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FlowBuilder from './builder/FlowBuilder.vue';
import { newFlowModel } from './builder/blocks';
import { TEMPLATES, templateModel } from './builder/templates';
import { saveFlowModel } from './builder/save';
import { useContactAttributes } from './useContactAttributes';
import FlowErrorNotice from './FlowErrorNotice.vue';
import { FLOW_CATEGORIES, alertWithTokenLink, tokenInboxId } from './helpers';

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
const contactAttributes = useContactAttributes();
const inboxId = ref('');
const name = ref('');
const categories = ref([]);
const cloneFlowId = ref('');
const isSaving = ref(false);
const errorMessage = ref('');
const errorInboxId = ref(null);
const builder = ref(null);
const showErrors = ref(false);
const currentModel = ref(null);
const blankModel = () =>
  newFlowModel({
    title: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.PAGE_TITLE', { number: 1 }),
    footerLabel: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_SUBMIT'),
  });
const initialModel = ref(blankModel());

// Ready templates ("" = blank). Picking one replaces the pages; when the pages
// were already changed, it asks first.
const templateId = ref('');
const pendingTemplateId = ref(null);
const templateOptions = computed(() => [
  { id: '', icon: 'i-lucide-file-plus' },
  ...TEMPLATES,
]);
const templateLabel = id =>
  id
    ? t(`WHATSAPP_FLOWS.BUILDER.TEMPLATES.${id}.NAME`)
    : t('WHATSAPP_FLOWS.BUILDER.TEMPLATES.BLANK');
const templateHint = id =>
  id
    ? t(`WHATSAPP_FLOWS.BUILDER.TEMPLATES.${id}.HINT`)
    : t('WHATSAPP_FLOWS.BUILDER.TEMPLATES.BLANK_HINT');
const isModelChanged = computed(
  () =>
    Boolean(currentModel.value) &&
    JSON.stringify(currentModel.value) !== JSON.stringify(initialModel.value)
);

// Name and category follow the template, unless the person typed their own.
const applyTemplate = id => {
  const previous = TEMPLATES.find(item => item.id === templateId.value);
  const template = TEMPLATES.find(item => item.id === id);
  pendingTemplateId.value = null;
  templateId.value = id;
  initialModel.value = id ? templateModel(id, t) : blankModel();
  // Name and category that only came from the previous template follow the
  // new choice; what the person typed stays.
  const nameFromPrevious =
    !name.value.trim() ||
    Boolean(previous && name.value === templateLabel(previous.id));
  const categoriesFromPrevious =
    !categories.value.length ||
    Boolean(
      previous &&
        categories.value.length === 1 &&
        categories.value[0] === previous.category
    );
  if (nameFromPrevious) name.value = template ? templateLabel(id) : '';
  if (categoriesFromPrevious) {
    categories.value = template ? [template.category] : [];
  }
};

const pickTemplate = id => {
  if (id === templateId.value && !isModelChanged.value) return;
  if (isModelChanged.value) {
    pendingTemplateId.value = id;
    return;
  }
  applyTemplate(id);
};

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
  errorInboxId.value = null;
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
      const { mappingSaved, ...saved } = await saveFlowModel(
        inboxId.value,
        data.id,
        currentModel.value
      );
      flow = saved;
      useAlert(
        mappingSaved
          ? t('WHATSAPP_FLOWS.CREATE.SUCCESS')
          : t('WHATSAPP_FLOWS.BUILDER.MAPPING_SAVE_ERROR')
      );
    } catch (error) {
      // Pages Meta refused stay saved in Chatwoot, marked as not sent; the
      // Flow screen then shows the warning and holds the publish.
      const kept = error?.response?.data?.flow;
      if (kept?.id === data.id) flow = { ...data, ...kept };
      alertWithTokenLink(
        kept?.pages_pending
          ? t('WHATSAPP_FLOWS.BUILDER.SAVE_AFTER_CREATE_PENDING')
          : t('WHATSAPP_FLOWS.BUILDER.SAVE_AFTER_CREATE_ERROR'),
        error,
        t('WHATSAPP_FLOWS.META_TOKEN.ACTION')
      );
    }
    emit('created', flow);
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.error || t('WHATSAPP_FLOWS.CREATE.ERROR');
    errorInboxId.value = tokenInboxId(error);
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

    <section
      v-if="!isCloning"
      class="flex flex-col gap-2"
      data-test-id="flow-templates"
    >
      <div class="flex flex-col gap-1">
        <h4 class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.BUILDER.TEMPLATES.TITLE') }}
        </h4>
        <p class="text-sm text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.TEMPLATES.DESCRIPTION') }}
        </p>
      </div>
      <div class="grid grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-3">
        <button
          v-for="item in templateOptions"
          :key="item.id || 'blank'"
          type="button"
          class="flex min-w-0 items-start gap-3 rounded-xl border p-3 text-start hover:bg-n-alpha-2"
          :class="
            templateId === item.id
              ? 'border-n-blue-8 bg-n-blue-2'
              : 'border-n-weak'
          "
          :aria-pressed="templateId === item.id"
          :data-test-id="`flow-template-${item.id || 'BLANK'}`"
          @click="pickTemplate(item.id)"
        >
          <Icon
            :icon="item.icon"
            class="mt-0.5 size-5 flex-shrink-0 text-n-slate-11"
          />
          <span class="flex min-w-0 flex-col gap-0.5">
            <span class="break-words text-sm font-medium text-n-slate-12">
              {{ templateLabel(item.id) }}
            </span>
            <span class="break-words text-xs text-n-slate-11">
              {{ templateHint(item.id) }}
            </span>
          </span>
        </button>
      </div>
      <div
        v-if="pendingTemplateId !== null"
        class="flex flex-col gap-2 rounded-xl bg-n-amber-3 p-3 sm:flex-row sm:items-center"
        data-test-id="flow-template-confirm"
      >
        <p class="min-w-0 flex-1 text-sm text-n-amber-11">
          {{
            t('WHATSAPP_FLOWS.BUILDER.TEMPLATES.REPLACE', {
              name: templateLabel(pendingTemplateId),
            })
          }}
        </p>
        <div class="flex gap-2">
          <NextButton
            sm
            :label="t('WHATSAPP_FLOWS.BUILDER.TEMPLATES.REPLACE_CONFIRM')"
            data-test-id="flow-template-replace"
            @click="applyTemplate(pendingTemplateId)"
          />
          <NextButton
            sm
            faded
            slate
            :label="t('WHATSAPP_FLOWS.CREATE.CANCEL')"
            @click="pendingTemplateId = null"
          />
        </div>
      </div>
    </section>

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
        :contact-attributes="contactAttributes"
        @change="value => (currentModel = value)"
      />
    </div>

    <FlowErrorNotice
      v-if="errorMessage"
      :message="errorMessage"
      :inbox-id="errorInboxId"
      data-test-id="flow-create-error"
    />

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
