<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiRoutinesAPI from 'dashboard/api/crmAiRoutines';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import RoutineForm from '../components/RoutineForm.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import {
  emptyRoutine,
  errorKey,
  hourLabel,
  toLocaleTag,
  weekdayName,
} from '../deliveryHelpers';

// Rotinas: requests to the AI agents that repeat at set times. Each one starts
// switched off; each run uses the account AI.
const { t, locale } = useI18n();
const { isAdmin } = useAdmin();

const routines = ref([]);
const agents = ref([]);
const max = ref(20);
const generalAgentOn = ref(false);
const isLoading = ref(true);
const hasError = ref(false);
// The routine on the form, or null with the form closed.
const editing = ref(null);
const isSaving = ref(false);
const removing = ref(null);
const removeDialog = ref(null);

const canAdd = computed(
  () =>
    routines.value.length < max.value && (isAdmin.value || agents.value.length)
);
// The routines of the general agent are for administrators.
const canChange = routine => routine.agent_id !== null || isAdmin.value;
const agentName = routine =>
  routine.agent_id === null
    ? t('CRM_AI_ROUTINES.GENERAL_AGENT')
    : agents.value.find(agent => agent.id === routine.agent_id)?.name ||
      t('CRM_AI_ROUTINES.DELETED_AGENT');
const scheduleText = routine => {
  const params = {
    time: hourLabel(routine.hour),
    day: weekdayName(routine.weekday, locale.value),
  };
  if (routine.frequency === 'monthly')
    return t('CRM_AI_ROUTINES.MONTHLY', { ...params, day: routine.month_day });
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`CRM_AI_ROUTINES.${routine.frequency.toUpperCase()}`, params);
};
const dateOf = iso =>
  new Intl.DateTimeFormat(toLocaleTag(locale.value), {
    dateStyle: 'short',
    timeZone: 'UTC',
  }).format(new Date(`${iso}T00:00:00Z`));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const errorText = code => t(errorKey(code));

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [list, team] = await Promise.all([
      CrmAiRoutinesAPI.get(),
      CrmAiAgentsAPI.get(),
    ]);
    routines.value = list.data.payload;
    max.value = list.data.max;
    generalAgentOn.value = list.data.general_agent_on;
    agents.value = team.data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const put = routine => {
  const known = routines.value.some(item => item.id === routine.id);
  routines.value = known
    ? routines.value.map(item => (item.id === routine.id ? routine : item))
    : [...routines.value, routine];
};

const showError = error =>
  useAlert(error?.response?.data?.message || t('CRM_AI_ROUTINES.SAVE_ERROR'));

const add = () => {
  editing.value = {
    ...emptyRoutine(),
    agent_id: isAdmin.value ? null : agents.value[0]?.id,
  };
};

const edit = routine => {
  editing.value = { ...routine };
};

const save = async ({ id, ...values }) => {
  isSaving.value = true;
  try {
    const { data } = id
      ? await CrmAiRoutinesAPI.update(id, values)
      : await CrmAiRoutinesAPI.create(values);
    put(data);
    editing.value = null;
    useAlert(t('CRM_AI_ROUTINES.SAVED'));
  } catch (error) {
    showError(error);
  } finally {
    isSaving.value = false;
  }
};

const toggle = async routine => {
  try {
    const { data } = await CrmAiRoutinesAPI.update(routine.id, {
      enabled: !routine.enabled,
    });
    put(data);
  } catch (error) {
    showError(error);
  }
};

const confirmRemove = routine => {
  removing.value = routine;
  removeDialog.value.open();
};

const remove = async () => {
  const { id } = removing.value;
  removeDialog.value.close();
  try {
    await CrmAiRoutinesAPI.delete(id);
    routines.value = routines.value.filter(item => item.id !== id);
    if (editing.value?.id === id) editing.value = null;
  } catch (error) {
    showError(error);
  }
};

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_ROUTINES.TITLE')"
    :description="t('CRM_AI_ROUTINES.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>

    <AiSetupWarning />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_ROUTINES.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_ROUTINES.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <div class="flex flex-wrap items-center justify-between gap-2">
        <div class="flex flex-col min-w-0">
          <p class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_ROUTINES.COUNT', { count: routines.length, max }) }}
          </p>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_AI_ROUTINES.COST') }}
          </p>
        </div>
        <Button
          v-if="!editing"
          :label="t('CRM_AI_ROUTINES.NEW')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          data-testid="routine-new"
          :disabled="!canAdd"
          @click="add"
        />
      </div>

      <RoutineForm
        v-if="editing"
        :key="editing.id || 'new'"
        :routine="editing"
        :agents="agents"
        :general-allowed="isAdmin"
        :general-agent-on="generalAgentOn"
        :is-saving="isSaving"
        @save="save"
        @cancel="editing = null"
      />

      <p
        v-if="!routines.length"
        class="p-6 mb-0 text-sm text-center border border-dashed rounded-xl border-n-strong text-n-slate-11"
        data-testid="routines-empty"
      >
        {{ t('CRM_AI_ROUTINES.EMPTY') }}
      </p>
      <ul v-else class="flex flex-col gap-3 p-0 m-0 list-none">
        <li
          v-for="routine in routines"
          :key="routine.id"
          class="flex items-start min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
          data-testid="routine"
        >
          <Switch
            :model-value="routine.enabled"
            class="mt-0.5 shrink-0"
            :disabled="!canChange(routine)"
            :aria-label="t('CRM_AI_ROUTINES.SWITCH', { name: routine.title })"
            @update:model-value="toggle(routine)"
          />
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              class="mb-0 text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12"
            >
              {{ routine.title }}
            </h3>
            <p class="mb-0 text-xs [overflow-wrap:anywhere] text-n-slate-11">
              {{ agentName(routine) }} · {{ scheduleText(routine) }}
              <template v-if="routine.last_run_on">
                ·
                {{
                  t('CRM_AI_ROUTINES.LAST_RUN', {
                    date: dateOf(routine.last_run_on),
                  })
                }}
              </template>
            </p>
            <p
              v-if="routine.last_error"
              class="mb-0 text-xs break-words text-n-ruby-11"
              data-testid="routine-error"
            >
              {{ errorText(routine.last_error) }}
            </p>
            <p
              v-if="routine.agent_id === null && !generalAgentOn"
              class="mb-0 text-xs break-words text-n-amber-11"
            >
              {{ t('CRM_AI_ROUTINES.GENERAL_OFF') }}
            </p>
            <div v-if="canChange(routine)" class="flex flex-wrap gap-2 mt-1">
              <Button
                :label="t('CRM_AI_ROUTINES.EDIT')"
                icon="i-lucide-pencil"
                variant="faded"
                color="slate"
                size="sm"
                type="button"
                data-testid="routine-edit"
                @click="edit(routine)"
              />
              <Button
                :label="t('CRM_AI_ROUTINES.DELETE')"
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                type="button"
                data-testid="routine-delete"
                @click="confirmRemove(routine)"
              />
            </div>
          </div>
        </li>
      </ul>
    </template>

    <Dialog
      ref="removeDialog"
      type="alert"
      :title="t('CRM_AI_ROUTINES.DELETE_TITLE')"
      :description="
        t('CRM_AI_ROUTINES.DELETE_HELP', { title: removing?.title || '' })
      "
      :confirm-button-label="t('CRM_AI_ROUTINES.DELETE')"
      @confirm="remove"
    />
  </CrmPageLayout>
</template>
