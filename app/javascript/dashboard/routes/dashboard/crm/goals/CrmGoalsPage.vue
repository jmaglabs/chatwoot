<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import CrmGoalsAPI from 'dashboard/api/crmGoals';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import GoalForm from './components/GoalForm.vue';
import GoalProgressRow from './components/GoalProgressRow.vue';
import { monthLabel, shiftMonth } from './helpers';

// CRM > Metas: the month of each seller against their goals, plus the team.
// Agents see their own row and the team total; administrators set goals.
const { t, locale } = useI18n();
const store = useStore();
const currentRole = useMapGetter('getCurrentRole');
const allAgents = useMapGetter('agents/getAgents');

const ALL = 'all';

const isAdmin = computed(() => currentRole.value === 'administrator');
// The first month comes from the server, in the account timezone, not from
// the browser clock.
const month = ref(null);
let syncingMonth = false;
const funnelId = ref(ALL);
const funnels = ref([]);
const progress = ref(null);
const isLoading = ref(true);
const hasError = ref(false);

// Form: null (closed), { goal } to edit or { defaults } to create.
const formState = ref(null);
const isSaving = ref(false);
const formError = ref('');
const confirmingId = ref(null);
const isDeleting = ref(false);

const funnelOptions = computed(() => [
  { value: ALL, label: t('CRM_GOALS.ALL_FUNNELS') },
  ...funnels.value.map(funnel => ({
    value: String(funnel.id),
    label: funnel.name,
  })),
]);

const selectedFunnelId = computed(() =>
  funnelId.value === ALL ? null : Number(funnelId.value)
);

const currentMonthLabel = computed(() =>
  month.value ? monthLabel(month.value, locale.value) : ''
);
const sellers = computed(() => progress.value?.sellers || []);
const sellerName = user => user.available_name || user.name;

const description = computed(() =>
  isAdmin.value ? t('CRM_GOALS.DESCRIPTION') : t('CRM_GOALS.DESCRIPTION_AGENT')
);

// Only the latest request may change the screen.
let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmGoalsAPI.progress({
      month: month.value,
      funnelId: selectedFunnelId.value,
    });
    if (request === lastRequest) {
      progress.value = data;
      if (!month.value && data?.month) {
        syncingMonth = true;
        month.value = data.month;
      }
    }
  } catch (error) {
    if (request === lastRequest) {
      hasError.value = true;
      progress.value = null;
    }
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

const loadFunnels = async () => {
  try {
    const { data } = await CrmFunnelsAPI.get();
    funnels.value = data.payload || [];
  } catch (error) {
    funnels.value = [];
  }
};

const closeForm = () => {
  formState.value = null;
  formError.value = '';
};

const changeMonth = delta => {
  if (!month.value) return;
  month.value = shiftMonth(month.value, delta);
};

const openNew = (defaults = {}) => {
  confirmingId.value = null;
  formError.value = '';
  formState.value = {
    defaults: { funnel_id: selectedFunnelId.value, ...defaults },
  };
};

const openEdit = (goal, user) => {
  confirmingId.value = null;
  formError.value = '';
  formState.value = {
    goal: {
      ...goal,
      user_id: user?.id ?? null,
      funnel_id: selectedFunnelId.value,
    },
  };
};

const errorOf = (error, fallback) =>
  error?.response?.data?.message || error?.response?.data?.error || fallback;

const saveGoal = async payload => {
  isSaving.value = true;
  formError.value = '';
  try {
    const editing = formState.value?.goal;
    if (editing) {
      await CrmGoalsAPI.update(editing.id, payload);
    } else {
      await CrmGoalsAPI.create(payload);
    }
    closeForm();
    useAlert(t('CRM_GOALS.SAVED'));
    // A goal of another month or funnel jumps the screen there.
    if (payload.month && payload.month !== month.value) {
      month.value = payload.month;
    } else {
      await load();
    }
  } catch (error) {
    formError.value = errorOf(error, t('CRM_GOALS.FORM.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const askDelete = goal => {
  confirmingId.value = goal?.id ?? null;
};

const deleteGoal = async goal => {
  isDeleting.value = true;
  try {
    await CrmGoalsAPI.delete(goal.id);
    confirmingId.value = null;
    useAlert(t('CRM_GOALS.DELETED'));
    await load();
  } catch (error) {
    useAlert(errorOf(error, t('CRM_GOALS.DELETE_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

watch([month, funnelId], () => {
  if (syncingMonth) {
    syncingMonth = false;
    return;
  }
  closeForm();
  confirmingId.value = null;
  load();
});

onMounted(() => {
  load();
  loadFunnels();
  if (isAdmin.value) store.dispatch('agents/get');
});
</script>

<template>
  <CrmPageLayout :title="t('CRM_GOALS.TITLE')" :description="description">
    <template v-if="isAdmin" #actions>
      <Button
        data-testid="crm-goal-new"
        :label="t('CRM_GOALS.NEW_GOAL')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="openNew()"
      />
    </template>

    <div class="flex flex-wrap items-end gap-3">
      <div class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_GOALS.MONTH_LABEL') }}
        </span>
        <div class="flex items-center h-10 gap-1">
          <Button
            data-testid="crm-goal-prev-month"
            icon="i-lucide-chevron-left"
            color="slate"
            variant="faded"
            size="sm"
            type="button"
            :aria-label="t('CRM_GOALS.PREVIOUS_MONTH')"
            :title="t('CRM_GOALS.PREVIOUS_MONTH')"
            class="max-sm:min-h-11 max-sm:min-w-11"
            :disabled="!month"
            @click="changeMonth(-1)"
          />
          <span
            data-testid="crm-goal-month"
            class="px-2 text-sm font-medium text-center first-letter:uppercase min-w-[9rem] text-n-slate-12"
          >
            {{ currentMonthLabel }}
          </span>
          <Button
            data-testid="crm-goal-next-month"
            icon="i-lucide-chevron-right"
            color="slate"
            variant="faded"
            size="sm"
            type="button"
            :aria-label="t('CRM_GOALS.NEXT_MONTH')"
            :title="t('CRM_GOALS.NEXT_MONTH')"
            class="max-sm:min-h-11 max-sm:min-w-11"
            :disabled="!month"
            @click="changeMonth(1)"
          />
        </div>
      </div>
      <label class="flex flex-col w-full gap-1 sm:w-64">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_GOALS.FUNNEL_LABEL') }}
        </span>
        <Select
          v-model="funnelId"
          data-testid="crm-goal-funnel-filter"
          class="!w-full [&>select]:w-full"
          :options="funnelOptions"
        />
      </label>
    </div>

    <GoalForm
      v-if="formState && month"
      :key="formState.goal ? `edit-${formState.goal.id}` : 'new'"
      :month="month"
      :funnels="funnels"
      :agents="allAgents"
      :goal="formState.goal || null"
      :defaults="formState.defaults || {}"
      :is-saving="isSaving"
      :error-message="formError"
      @submit="saveGoal"
      @cancel="closeForm"
    />

    <div v-if="isLoading && !progress" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_GOALS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_GOALS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <template v-else-if="progress">
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        :class="isLoading ? 'opacity-60' : ''"
      >
        <GoalProgressRow
          :title="t('CRM_GOALS.TEAM')"
          :hint="t('CRM_GOALS.TEAM_HINT')"
          :row="progress.team"
          :can-manage="isAdmin"
          :confirming-id="confirmingId"
          :is-deleting="isDeleting"
          highlighted
          @create="metric => openNew({ user_id: null, metric })"
          @edit="goal => openEdit(goal, null)"
          @delete="askDelete"
          @confirm-delete="deleteGoal"
        />
        <GoalProgressRow
          v-for="row in sellers"
          :key="row.user.id"
          :title="sellerName(row.user)"
          :row="row"
          :can-manage="isAdmin"
          :confirming-id="confirmingId"
          :is-deleting="isDeleting"
          @create="metric => openNew({ user_id: row.user.id, metric })"
          @edit="goal => openEdit(goal, row.user)"
          @delete="askDelete"
          @confirm-delete="deleteGoal"
        />
      </ul>
      <CrmEmptyState
        v-if="!sellers.length"
        data-testid="crm-goals-empty"
        icon="i-lucide-target"
        :title="t('CRM_GOALS.EMPTY')"
        :hint="isAdmin ? t('CRM_GOALS.EMPTY_ADMIN') : ''"
      />
    </template>
  </CrmPageLayout>
</template>
