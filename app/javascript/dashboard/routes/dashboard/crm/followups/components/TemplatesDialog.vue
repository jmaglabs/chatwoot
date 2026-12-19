<script setup>
import { computed, nextTick, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { durationParts } from '../../funnels/helpers/time';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import { TRIGGER_ICONS } from '../helpers/constants';

// Ready-made follow-ups. Picking one creates a normal flow, switched off, and
// the page opens it for editing. Templates that start by stage ask for it here.
const emit = defineEmits(['created']);

const { t } = useI18n();

const dialogRef = ref(null);
const templates = ref([]);
const funnels = ref([]);
const isLoading = ref(false);
const hasError = ref(false);
const isSaving = ref(false);
const selectedId = ref('');
const stage = reactive({ funnel_id: '', stage_id: '' });

// What a template asks for opens under it: keep it in sight.
const itemRefs = ref([]);
watch(selectedId, async id => {
  if (!id) return;
  await nextTick();
  const index = templates.value.findIndex(template => template.id === id);
  itemRefs.value[index]?.scrollIntoView?.({ block: 'nearest' });
});

const selected = computed(() =>
  templates.value.find(template => template.id === selectedId.value)
);
const needsStage = computed(
  () => selected.value?.trigger_type === 'stage_entered'
);
const isReady = computed(
  () =>
    Boolean(selected.value) && (!needsStage.value || Boolean(stage.stage_id))
);
const toOptions = items =>
  (items || []).map(({ id, name }) => ({ value: id, label: name }));
const funnelOptions = computed(() => toOptions(funnels.value));
const stageOptions = computed(() =>
  toOptions(
    funnels.value.find(funnel => String(funnel.id) === String(stage.funnel_id))
      ?.stages
  )
);

const pickFunnel = id => {
  stage.funnel_id = id;
  stage.stage_id = '';
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [templatesResponse, funnelsResponse] = await Promise.all([
      CrmFollowupsAPI.getTemplates(),
      CrmFunnelsAPI.get(),
    ]);
    templates.value = templatesResponse.data.payload || [];
    funnels.value = funnelsResponse.data.payload || [];
    if (funnels.value.length === 1) pickFunnel(funnels.value[0].id);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const open = () => {
  selectedId.value = '';
  pickFunnel('');
  dialogRef.value?.open();
  load();
};

// "3 mensagens em 6 dias", calculated by the server from the steps.
const summary = template => {
  const count = template.messages_count;
  const messages = t('CRM_FOLLOWUPS.TEMPLATES.MESSAGES', { count }, count);
  const { unit, count: amount } = durationParts(template.duration);
  if (unit === 'now') return messages;
  return t('CRM_FOLLOWUPS.TEMPLATES.IN', {
    messages,
    duration: t(`CRM_FOLLOWUPS.UNITS_COUNT.${unit}`, { count: amount }, amount),
  });
};

const create = async () => {
  if (!isReady.value || isSaving.value) return;
  isSaving.value = true;
  try {
    const { data } = await CrmFollowupsAPI.createFromTemplate({
      template_id: selectedId.value,
      ...(needsStage.value ? stage : {}),
    });
    dialogRef.value?.close();
    useAlert(t('CRM_FOLLOWUPS.TEMPLATES.CREATED'));
    emit('created', data);
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="2xl"
    :title="t('CRM_FOLLOWUPS.TEMPLATES.TITLE')"
    :confirm-button-label="t('CRM_FOLLOWUPS.TEMPLATES.USE')"
    :cancel-button-label="t('CRM_FOLLOWUPS.CANCEL')"
    :disable-confirm-button="!isReady"
    :is-loading="isSaving"
    @confirm="create"
  >
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-6 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_FOLLOWUPS.TEMPLATES.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_FOLLOWUPS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <div
      v-else
      class="flex flex-col gap-2 overflow-y-auto max-h-[55vh] p-0.5"
      role="radiogroup"
      :aria-label="t('CRM_FOLLOWUPS.TEMPLATES.TITLE')"
    >
      <div
        v-for="template in templates"
        :key="template.id"
        ref="itemRefs"
        class="flex flex-col flex-shrink-0 border rounded-xl"
        :class="
          template.id === selectedId
            ? 'border-n-brand bg-n-alpha-2'
            : 'border-n-weak'
        "
        data-test="template"
      >
        <label
          class="flex items-start gap-3 p-3 cursor-pointer rounded-xl has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
        >
          <input
            v-model="selectedId"
            type="radio"
            name="crm-followup-template"
            class="flex-shrink-0 m-0 mt-1"
            :value="template.id"
          />
          <span class="flex flex-col flex-1 min-w-0 gap-1">
            <span class="text-sm font-medium break-words text-n-slate-12">
              {{ template.name }}
            </span>
            <span class="text-sm font-normal break-words text-n-slate-11">
              {{ template.description }}
            </span>
            <span
              class="flex flex-wrap items-center text-xs font-normal gap-x-3 gap-y-1 text-n-slate-11"
            >
              <span class="inline-flex items-center gap-1">
                <Icon
                  :icon="TRIGGER_ICONS[template.trigger_type]"
                  class="flex-shrink-0 size-3.5"
                />
                {{ t(`CRM_FOLLOWUPS.TRIGGERS.${template.trigger_type}`) }}
              </span>
              <span data-test="template-summary">{{ summary(template) }}</span>
            </span>
          </span>
        </label>
        <div
          v-if="
            template.id === selectedId && (needsStage || template.beyond_a_day)
          "
          class="flex flex-col gap-3 px-3 pb-3"
        >
          <p
            v-if="needsStage && !funnels.length"
            class="mb-0 text-sm text-n-amber-11"
            data-test="no-funnels"
          >
            {{ t('CRM_FOLLOWUPS.TEMPLATES.NO_FUNNELS') }}
          </p>
          <div
            v-else-if="needsStage"
            class="grid grid-cols-1 gap-3 sm:grid-cols-2"
          >
            <label class="flex flex-col min-w-0 gap-1">
              <span class="text-sm font-medium text-n-slate-12">
                {{ t('CRM_FOLLOWUPS.EDITOR.FUNNEL') }}
              </span>
              <Select
                :model-value="stage.funnel_id"
                class="!w-full [&>select]:w-full"
                data-field="template-funnel"
                :options="funnelOptions"
                :placeholder="t('CRM_FOLLOWUPS.SELECT_PLACEHOLDER')"
                @update:model-value="pickFunnel"
              />
            </label>
            <label class="flex flex-col min-w-0 gap-1">
              <span class="text-sm font-medium text-n-slate-12">
                {{ t('CRM_FOLLOWUPS.EDITOR.STAGE') }}
              </span>
              <Select
                v-model="stage.stage_id"
                class="!w-full [&>select]:w-full"
                data-field="template-stage"
                :options="stageOptions"
                :placeholder="t('CRM_FOLLOWUPS.SELECT_PLACEHOLDER')"
                :disabled="!stage.funnel_id"
              />
            </label>
          </div>
          <p
            v-if="template.beyond_a_day"
            class="mb-0 text-xs break-words text-n-slate-11"
            data-test="window-hint"
          >
            {{ t('CRM_FOLLOWUPS.TEMPLATES.WINDOW_HINT') }}
          </p>
        </div>
      </div>
    </div>
  </Dialog>
</template>
