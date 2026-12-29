<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { ACTIVITY_TABS, ROUTES, RUN_VIEWS, formatDate } from '../helpers';
import { errorText, skipText, stopText } from '../backgroundRuns';
import {
  AUDIENCES,
  AUDIT_STATUSES,
  DEFAULT_AUDIT_STATUSES,
  FIELD_CLASS,
  settingParams,
  validRunAt,
} from '../audit';

// How the daily audit runs: on or off, at what time, which inboxes, whose
// service (people, AI or both), conversations in which status, calls and whether each attendant sees their
// own summary. How many conversations it reads is the one limit of the Curador
// e Auditor ("Leitura das conversas"), so it is not here. showEstimate: what it
// may cost, off when the cost of the daily reading is already on the screen.
// embedded: inside the tabs of the Curador, Auditor e Treinador, whose Salvar
// saves everything and whose Geral has the switch, so both are left out here;
// that dialog reads isDirty, isValid and params() from this component.
const props = defineProps({
  data: { type: Object, required: true },
  showEstimate: { type: Boolean, default: true },
  embedded: { type: Boolean, default: false },
});
const emit = defineEmits(['saved']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const inboxes = useMapGetter('inboxes/getInboxes');

const form = reactive({});
const isSaving = ref(false);

const savedForm = data => {
  const setting = data.setting || {};
  return {
    enabled: Boolean(setting.enabled),
    run_at: setting.run_at || '23:00',
    audience: setting.audience || 'both',
    inbox_ids: [...(setting.inbox_ids || [])].map(Number),
    conversation_statuses: [
      ...(setting.conversation_statuses || DEFAULT_AUDIT_STATUSES),
    ],
    include_calls: setting.include_calls !== false,
    share_with_agents: Boolean(setting.share_with_agents),
  };
};
// A saved criterion brings the settings again: what was changed here and is
// not saved yet stays as it is.
const same = (one, other) =>
  Array.isArray(one)
    ? [...one].sort().join() === [...other].sort().join()
    : one === other;
watch(
  () => props.data,
  (data, before) => {
    const old = before && savedForm(before);
    Object.entries(savedForm(data)).forEach(([field, value]) => {
      if (!old || same(form[field], old[field])) form[field] = value;
    });
  },
  { immediate: true }
);

const activeCriteria = computed(
  () => (props.data.criteria || []).filter(criterion => criterion.active).length
);
const runAtValid = computed(() => validRunAt(form.run_at));
const needsCriteria = computed(() => form.enabled && !activeCriteria.value);
const statusesValid = computed(() => form.conversation_statuses.length > 0);
const isValid = computed(() => runAtValid.value && statusesValid.value);
const canSave = computed(
  () => isValid.value && !needsCriteria.value && !isSaving.value
);

// The switch and its own Salvar are not here when embedded.
const params = () => {
  const { enabled, ...rest } = settingParams(form);
  return props.embedded ? rest : { enabled, ...rest };
};
const isDirty = computed(() => {
  const saved = savedForm(props.data);
  return Object.keys(saved)
    .filter(field => field !== 'enabled' || !props.embedded)
    .some(field => !same(form[field], saved[field]));
});
defineExpose({ isDirty, isValid, params });

const audienceLabel = audience =>
  ({
    both: t('CRM_AI_AUDIT.SETTINGS.AUDIENCE_BOTH'),
    humans: t('CRM_AI_AUDIT.SETTINGS.AUDIENCE_HUMANS'),
    ai: t('CRM_AI_AUDIT.SETTINGS.AUDIENCE_AI'),
  })[audience];

const statusLabel = status =>
  ({
    resolved: t('CRM_AI_AUDIT.SETTINGS.STATUSES.RESOLVED'),
    snoozed: t('CRM_AI_AUDIT.SETTINGS.STATUSES.SNOOZED'),
    open: t('CRM_AI_AUDIT.SETTINGS.STATUSES.OPEN'),
    pending: t('CRM_AI_AUDIT.SETTINGS.STATUSES.PENDING'),
  })[status];

const toggle = (field, item, checked) => {
  form[field] = checked
    ? [...new Set([...form[field], item])]
    : form[field].filter(value => value !== item);
};

const estimate = computed(() => props.data.estimate || {});
const money = cents => formatUsd(cents, locale.value);
const estimateText = computed(() => {
  const n = estimate.value.reviews_per_day || 0;
  // Plural by n: "cerca de 1 atendimento", "cerca de 2 atendimentos".
  return t(
    'CRM_AI_AUDIT.SETTINGS.ESTIMATE',
    {
      n,
      daily: money(estimate.value.daily_cents),
      monthly: money(estimate.value.monthly_cents),
    },
    n
  );
});
const estimateBasis = computed(() =>
  estimate.value.basis === 'history'
    ? t('CRM_AI_AUDIT.SETTINGS.ESTIMATE_HISTORY', {
        each: money(estimate.value.per_review_cents),
      })
    : t('CRM_AI_AUDIT.SETTINGS.ESTIMATE_PRICE', {
        each: money(estimate.value.per_review_cents),
      })
);
const maxText = computed(() =>
  estimate.value.max_daily_cents == null
    ? ''
    : t('CRM_AI_AUDIT.SETTINGS.ESTIMATE_MAX', {
        max: money(estimate.value.max_daily_cents),
      })
);

const lastRun = computed(() => props.data.last_run);
const lastRunText = computed(() => {
  const run = lastRun.value;
  if (!run) return t('CRM_AI_AUDIT.SETTINGS.NEVER_RAN');
  const when = formatDate(run.started_at, locale.value);
  if (run.status === 'skipped') {
    return t('CRM_AI_AUDIT.SETTINGS.LAST_SKIPPED', {
      when,
      reason: skipText(t, run.skip_reason),
    });
  }
  if (run.status === 'error') {
    const reason = errorText(t, run);
    return reason
      ? t('CRM_AI_AUDIT.SETTINGS.LAST_ERROR_REASON', { when, reason })
      : t('CRM_AI_AUDIT.SETTINGS.LAST_ERROR', { when });
  }
  if (run.status === 'running') {
    return t('CRM_AI_AUDIT.SETTINGS.LAST_RUNNING', { when });
  }
  const done = t(
    'CRM_AI_AUDIT.SETTINGS.LAST_OK',
    { when, n: run.items_processed },
    run.items_processed
  );
  return [done, stopText(t, run)].filter(Boolean).join(' ');
});
const runsLink = computed(() =>
  accountScopedRoute(
    ROUTES.ACTIVITY,
    {},
    {
      aba: ACTIVITY_TABS.RUNS,
      ver: RUN_VIEWS.BACKGROUND,
      tipo: 'daily_audit',
    }
  )
);

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    const { data } = await CrmAiAuditAPI.update(params());
    emit('saved', data);
    useAlert(t('CRM_AI_AUDIT.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(t('CRM_AI_AUDIT.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    data-testid="audit-settings"
  >
    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h2 class="mb-0 text-base font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AUDIT.SETTINGS.TITLE') }}
        </h2>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CRM_AI_AUDIT.SETTINGS.HELP') }}
        </p>
      </div>
      <label
        v-if="!embedded"
        class="flex items-center gap-2 text-sm shrink-0 text-n-slate-12"
      >
        <Switch v-model="form.enabled" data-testid="audit-enabled" />
        {{
          form.enabled
            ? t('CRM_AI_AUDIT.SETTINGS.ON')
            : t('CRM_AI_AUDIT.SETTINGS.OFF')
        }}
      </label>
    </div>
    <p
      v-if="needsCriteria && !embedded"
      role="alert"
      data-testid="audit-needs-criteria"
      class="mb-0 text-sm text-n-ruby-11"
    >
      {{ t('CRM_AI_AUDIT.SETTINGS.NEEDS_CRITERIA') }}
    </p>

    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.RUN_AT') }}
        <input
          v-model="form.run_at"
          type="time"
          data-testid="audit-run-at"
          :class="FIELD_CLASS"
          class="max-w-40"
          :aria-invalid="!runAtValid"
        />
        <span
          v-if="embedded && !runAtValid"
          role="alert"
          class="text-xs break-words text-n-ruby-11"
          data-testid="audit-run-at-invalid"
        >
          {{ t('CRM_AI_AUDIT.SETTINGS.RUN_AT_INVALID') }}
        </span>
        <span class="text-xs break-words text-n-slate-11">
          {{
            t('CRM_AI_AUDIT.SETTINGS.RUN_AT_HELP', {
              zone: data.timezone || '',
            })
          }}
        </span>
      </label>
    </div>

    <fieldset class="flex flex-col min-w-0 gap-2 m-0 p-0 border-0">
      <legend class="mb-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.STATUSES.LABEL') }}
      </legend>
      <div class="flex flex-wrap gap-x-6 gap-y-2">
        <label
          v-for="status in AUDIT_STATUSES"
          :key="status"
          class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
        >
          <Checkbox
            class="shrink-0"
            :data-testid="`audit-status-${status}`"
            :model-value="form.conversation_statuses.includes(status)"
            @update:model-value="
              checked => toggle('conversation_statuses', status, checked)
            "
          />
          <span class="break-words">{{ statusLabel(status) }}</span>
        </label>
      </div>
      <p
        v-if="!statusesValid"
        role="alert"
        class="mb-0 text-xs break-words text-n-ruby-11"
        data-testid="audit-status-invalid"
      >
        {{ t('CRM_AI_AUDIT.SETTINGS.STATUSES.INVALID') }}
      </p>
      <p class="mb-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_AUDIT.SETTINGS.STATUSES.HELP') }}
      </p>
    </fieldset>

    <fieldset class="flex flex-col min-w-0 gap-2 m-0 p-0 border-0">
      <legend class="mb-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.AUDIENCE') }}
      </legend>
      <div class="flex flex-wrap gap-x-6 gap-y-2">
        <label
          v-for="audience in AUDIENCES"
          :key="audience"
          class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
        >
          <input
            v-model="form.audience"
            type="radio"
            name="audit-audience"
            :value="audience"
            :data-testid="`audit-audience-${audience}`"
          />
          <span class="break-words">{{ audienceLabel(audience) }}</span>
        </label>
      </div>
    </fieldset>

    <fieldset class="flex flex-col min-w-0 gap-2 m-0 p-0 border-0">
      <legend class="mb-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.INBOXES') }}
      </legend>
      <p class="mb-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_AUDIT.SETTINGS.INBOXES_HELP') }}
      </p>
      <ul
        v-if="inboxes.length"
        class="grid grid-cols-1 gap-2 m-0 list-none sm:grid-cols-2"
      >
        <li v-for="inbox in inboxes" :key="inbox.id" class="min-w-0">
          <label
            class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              data-testid="audit-inbox"
              :model-value="form.inbox_ids.includes(inbox.id)"
              @update:model-value="
                checked => toggle('inbox_ids', inbox.id, checked)
              "
            />
            <span class="min-w-0 break-words">{{ inbox.name }}</span>
          </label>
        </li>
      </ul>
    </fieldset>

    <div class="flex flex-col gap-2">
      <label
        class="flex items-start gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          v-model="form.include_calls"
          class="mt-0.5 shrink-0"
          data-testid="audit-include-calls"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="break-words">{{
            t('CRM_AI_AUDIT.SETTINGS.CALLS')
          }}</span>
          <span class="text-xs break-words text-n-slate-11">{{
            t('CRM_AI_AUDIT.SETTINGS.CALLS_HELP')
          }}</span>
        </span>
      </label>
      <label
        class="flex items-start gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          v-model="form.share_with_agents"
          class="mt-0.5 shrink-0"
          data-testid="audit-share"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="break-words">{{
            t('CRM_AI_AUDIT.SETTINGS.SHARE')
          }}</span>
          <span class="text-xs break-words text-n-slate-11">{{
            t('CRM_AI_AUDIT.SETTINGS.SHARE_HELP')
          }}</span>
        </span>
      </label>
    </div>

    <div
      v-if="showEstimate"
      class="flex flex-col gap-1 p-3 rounded-lg bg-n-alpha-1"
      data-testid="audit-estimate"
    >
      <span class="text-sm font-medium break-words text-n-slate-12">
        {{ estimateText }}
      </span>
      <span class="text-xs break-words text-n-slate-11">
        {{ estimateBasis }} {{ maxText }}
      </span>
    </div>

    <p
      class="flex flex-wrap items-center mb-0 text-xs gap-x-2 gap-y-1 text-n-slate-11"
      data-testid="audit-last-run"
    >
      <span class="break-words">{{ lastRunText }}</span>
      <RouterLink
        :to="runsLink"
        class="font-medium text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_AUDIT.SETTINGS.SEE_RUNS') }}
      </RouterLink>
    </p>

    <div v-if="!embedded" class="flex flex-wrap justify-end gap-2">
      <Button
        data-testid="audit-settings-save"
        :label="t('CRM_AI_AUDIT.SETTINGS.SAVE')"
        size="sm"
        type="button"
        :disabled="!canSave"
        :is-loading="isSaving"
        @click="save"
      />
    </div>
  </section>
</template>
