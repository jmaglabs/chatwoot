<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import StageMeaningFields from '../components/StageMeaningFields.vue';
import { useFunnelFormat } from '../composables/useFunnelFormat';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { ROUTES, STAGE_COLORS, STAGE_KINDS } from '../helpers/constants';
import {
  aiDescriptionPayload,
  meaningFormValue,
  meaningPayload,
} from '../helpers/stageMeaning';

// Create or edit one stage of a funnel (administrators), and delete it.
const { t } = useI18n();
const router = useRouter();
const { route, accountScopedRoute } = useAccount();
const { kindLabel } = useFunnelFormat();

const NAME_MAX = 80;

const funnel = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const name = ref('');
const color = ref('');
const kind = ref('');
const meaning = ref('');
const aiDescription = ref('');
const submitted = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const deleteDialog = ref(null);
const isDeleting = ref(false);
const taskCount = ref(null);
const isCounting = ref(false);
const moveTo = ref('');
let loadCount = 0;

const funnelId = computed(() => Number(route.params.funnelId));
const stageId = computed(() => Number(route.params.stageId) || null);
const isNew = computed(() => route.name === ROUTES.STAGE_NEW);
const stages = computed(() => funnel.value?.stages || []);

const stage = computed(() =>
  isNew.value
    ? null
    : stages.value.find(item => item.id === stageId.value) || null
);

const isMissing = computed(
  () => !!funnel.value && !isNew.value && !stage.value
);

const otherStages = computed(() =>
  stages.value.filter(item => item.id !== stageId.value)
);

const settingsRoute = computed(() =>
  accountScopedRoute(
    ROUTES.SETTINGS,
    { funnelId: funnelId.value },
    { section: 'stages' }
  )
);

const goBack = () => router.push(settingsRoute.value);

// Names of the palette colors, for screen readers and tooltips.
const colorNames = () => ({
  '#64748B': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.GRAY'),
  '#3B82F6': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.BLUE'),
  '#6366F1': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.INDIGO'),
  '#8B5CF6': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.VIOLET'),
  '#D946EF': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.PINK'),
  '#06B6D4': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.CYAN'),
  '#14B8A6': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.TEAL'),
  '#22C55E': t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.GREEN'),
});

const colors = computed(() => {
  const names = colorNames();
  const list = STAGE_COLORS.map(value => ({ value, label: names[value] }));
  const current = stage.value?.color;
  if (current && !STAGE_COLORS.includes(current.toUpperCase())) {
    list.push({
      value: current,
      label: t('CRM_FUNNELS.SETTINGS.STAGES.COLORS.CURRENT'),
    });
  }
  return list;
});

const isSelectedColor = value =>
  !!color.value && color.value.toUpperCase() === value.toUpperCase();

// One won and one lost stage per funnel.
const kindOptions = computed(() =>
  STAGE_KINDS.map(value => {
    const taken =
      value !== 'open' && otherStages.value.some(item => item.kind === value);
    return {
      value,
      label: taken
        ? t('CRM_FUNNELS.SETTINGS.STAGES.KIND_TAKEN', {
            kind: kindLabel(value),
          })
        : kindLabel(value),
      disabled: taken,
    };
  })
);

const moveOptions = computed(() =>
  otherStages.value.map(item => ({ value: item.id, label: item.name }))
);

const nameError = computed(() =>
  submitted.value && !name.value.trim()
    ? t('CRM_FUNNELS.SETTINGS.STAGES.NAME_REQUIRED')
    : ''
);

const kindError = computed(() =>
  submitted.value && !kind.value
    ? t('CRM_FUNNELS.SETTINGS.STAGES.KIND_REQUIRED')
    : ''
);

const needsMoveTarget = computed(() => taskCount.value !== 0);

const fillForm = () => {
  name.value = stage.value?.name || '';
  color.value = stage.value?.color || '';
  kind.value = stage.value?.kind || '';
  meaning.value = meaningFormValue(stage.value?.meaning);
  aiDescription.value = stage.value?.ai_description || '';
  submitted.value = false;
  saveError.value = '';
};

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmFunnelsAPI.show(funnelId.value);
    if (current !== loadCount) return;
    funnel.value = data;
    fillForm();
  } catch (error) {
    if (current !== loadCount) return;
    funnel.value = null;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const onSubmit = async () => {
  submitted.value = true;
  if (nameError.value || kindError.value) return;
  isSaving.value = true;
  saveError.value = '';
  const payload = {
    name: name.value.trim(),
    kind: kind.value,
    meaning: meaningPayload(meaning.value),
    ai_description: aiDescriptionPayload(aiDescription.value),
  };
  // Without a choice the server uses gray.
  if (color.value) payload.color = color.value;
  try {
    if (isNew.value) {
      await CrmFunnelsAPI.createStage(funnelId.value, payload);
      useAlert(t('CRM_FUNNELS.SETTINGS.STAGES.ADDED'));
    } else {
      await CrmFunnelsAPI.updateStage(funnelId.value, stageId.value, payload);
      useAlert(t('CRM_FUNNELS.SETTINGS.STAGES.SAVED'));
    }
    goBack();
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const countTasks = async () => {
  isCounting.value = true;
  taskCount.value = null;
  try {
    const { data } = await CrmFunnelsAPI.getTasks(funnelId.value, {
      stage_id: stageId.value,
      page: 1,
    });
    const count = Number(data.meta?.stage_counts?.[stageId.value]);
    taskCount.value = Number.isFinite(count) ? count : null;
  } catch (error) {
    // Unknown count: a destination is asked for to be safe.
    taskCount.value = null;
  } finally {
    isCounting.value = false;
  }
};

const openDelete = () => {
  moveTo.value = '';
  deleteDialog.value?.open();
  countTasks();
};

const confirmDelete = async () => {
  if (needsMoveTarget.value && !moveTo.value) return;
  isDeleting.value = true;
  try {
    await CrmFunnelsAPI.deleteStage(
      funnelId.value,
      stageId.value,
      moveTo.value || undefined
    );
    deleteDialog.value?.close();
    useAlert(t('CRM_FUNNELS.SETTINGS.STAGES.DELETED'));
    goBack();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

watch(
  () => [funnelId.value, stageId.value, route.name],
  () => {
    if (funnelId.value) load();
  },
  { immediate: true }
);
</script>

<template>
  <main
    class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto bg-n-surface-1"
  >
    <div
      class="flex flex-col w-full max-w-5xl gap-6 px-4 pt-4 pb-8 mx-auto sm:px-6"
    >
      <div>
        <Button
          :label="t('CRM_FUNNELS.SETTINGS.STAGES.BACK')"
          icon="i-lucide-arrow-left"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          @click="goBack"
        />
      </div>

      <div v-if="isLoading && !funnel" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ t('CRM_FUNNELS.SETTINGS.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_FUNNELS.RETRY')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
      <p
        v-else-if="isMissing"
        class="py-10 text-sm text-center text-n-slate-11 mb-0"
      >
        {{ t('CRM_FUNNELS.SETTINGS.STAGES.NOT_FOUND') }}
      </p>
      <template v-else-if="funnel">
        <header class="flex flex-col gap-1">
          <h1 class="text-heading-1 text-n-slate-12 mb-0">
            {{
              isNew
                ? t('CRM_FUNNELS.SETTINGS.STAGES.ADD_TITLE')
                : t('CRM_FUNNELS.SETTINGS.STAGES.EDIT_TITLE')
            }}
          </h1>
          <p class="text-sm text-n-slate-11 mb-0">{{ funnel.name }}</p>
        </header>

        <form class="flex flex-col gap-5" novalidate @submit.prevent="onSubmit">
          <Input
            id="crm-stage-name"
            v-model="name"
            :label="t('CRM_FUNNELS.SETTINGS.STAGES.NAME_LABEL')"
            :placeholder="t('CRM_FUNNELS.SETTINGS.STAGES.NAME_PLACEHOLDER')"
            :message="nameError"
            :message-type="nameError ? 'error' : 'info'"
            :maxlength="NAME_MAX"
            :disabled="isSaving"
          />

          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_FUNNELS.SETTINGS.STAGES.KIND_LABEL') }}
            </span>
            <Select
              v-model="kind"
              class="!w-full [&>select]:w-full"
              :options="kindOptions"
              :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
              :error="kindError"
              :disabled="isSaving"
            />
            <span v-if="kindError" class="text-sm text-n-ruby-9">
              {{ kindError }}
            </span>
            <span v-else class="text-sm text-n-slate-11">
              {{ t('CRM_FUNNELS.SETTINGS.STAGES.KIND_HINT') }}
            </span>
          </label>

          <StageMeaningFields
            v-model:meaning="meaning"
            v-model:ai-description="aiDescription"
            :disabled="isSaving"
          />

          <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
            <legend class="mb-1 text-sm font-medium text-n-slate-12">
              {{ t('CRM_FUNNELS.SETTINGS.STAGES.COLOR_LABEL') }}
            </legend>
            <div class="flex flex-wrap items-center gap-2">
              <label
                v-for="item in colors"
                :key="item.value"
                class="relative flex items-center justify-center rounded-full cursor-pointer size-8 has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
                :class="
                  isSelectedColor(item.value)
                    ? 'outline outline-2 outline-offset-2 outline-n-slate-12'
                    : ''
                "
                :style="{ backgroundColor: item.value }"
                :title="item.label"
              >
                <input
                  v-model="color"
                  type="radio"
                  name="crm-stage-color"
                  class="sr-only"
                  :value="item.value"
                  :aria-label="item.label"
                  :disabled="isSaving"
                />
                <Icon
                  v-if="isSelectedColor(item.value)"
                  icon="i-lucide-check"
                  class="text-white size-4"
                />
              </label>
            </div>
            <p v-if="isNew" class="text-sm text-n-slate-11 mb-0">
              {{ t('CRM_FUNNELS.SETTINGS.STAGES.COLOR_HINT') }}
            </p>
          </fieldset>

          <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11 mb-0">
            {{ saveError }}
          </p>

          <div class="flex items-center gap-2">
            <Button
              type="submit"
              :label="
                isNew
                  ? t('CRM_FUNNELS.SETTINGS.STAGES.ADD')
                  : t('CRM_FUNNELS.SETTINGS.STAGES.SAVE')
              "
              :is-loading="isSaving"
              :disabled="isSaving"
            />
            <Button
              type="button"
              color="slate"
              variant="faded"
              :label="t('CRM_FUNNELS.CANCEL')"
              :disabled="isSaving"
              @click="goBack"
            />
          </div>
        </form>

        <section
          v-if="!isNew"
          class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
          aria-labelledby="crm-stage-delete-title"
        >
          <h2
            id="crm-stage-delete-title"
            class="text-sm font-medium text-n-slate-12 mb-0"
          >
            {{ t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_CONFIRM') }}
          </h2>
          <p class="text-sm text-n-slate-11 mb-0">
            {{
              otherStages.length
                ? t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_DESCRIPTION')
                : t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_LAST')
            }}
          </p>
          <div>
            <Button
              :label="t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_CONFIRM')"
              icon="i-lucide-trash-2"
              size="sm"
              color="slate"
              variant="faded"
              type="button"
              :disabled="!otherStages.length"
              @click="openDelete"
            />
          </div>
        </section>
      </template>
    </div>

    <Dialog
      ref="deleteDialog"
      type="edit"
      :title="
        t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_TITLE', {
          name: stage?.name || '',
        })
      "
      :description="t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_DESCRIPTION')"
      :confirm-button-label="t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_CONFIRM')"
      :cancel-button-label="t('CRM_FUNNELS.CANCEL')"
      :is-loading="isDeleting"
      :disable-confirm-button="isCounting || (needsMoveTarget && !moveTo)"
      @confirm="confirmDelete"
    >
      <div v-if="isCounting" class="flex justify-center py-2">
        <Spinner :size="20" class="text-n-slate-11" />
      </div>
      <label v-else-if="needsMoveTarget" class="flex flex-col gap-1">
        <span class="text-sm text-n-slate-12">
          {{
            taskCount
              ? t(
                  'CRM_FUNNELS.SETTINGS.STAGES.DELETE_HAS_TASKS',
                  { count: taskCount },
                  taskCount
                )
              : t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_MOVE_LABEL')
          }}
        </span>
        <Select
          v-model="moveTo"
          class="!w-full [&>select]:w-full"
          :options="moveOptions"
          :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
          :aria-label="t('CRM_FUNNELS.SETTINGS.STAGES.DELETE_MOVE_LABEL')"
          :disabled="isDeleting"
        />
      </label>
    </Dialog>
  </main>
</template>
