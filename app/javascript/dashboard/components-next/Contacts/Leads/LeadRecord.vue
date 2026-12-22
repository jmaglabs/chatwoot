<script setup>
import {
  computed,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import { emitter } from 'shared/helpers/mitt';
import ContactAPI from 'dashboard/api/contacts';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { ROUTES } from 'dashboard/routes/dashboard/crm/funnels/helpers/constants';
import {
  formatDateTime,
  fromDateTimeInput,
  toDateTimeInput,
} from 'dashboard/routes/dashboard/crm/funnels/helpers/time';
import {
  centsToInput,
  formatCents,
  parseMoneyToCents,
} from 'dashboard/routes/dashboard/settings/crmAi/helpers';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import LeadBadge from './LeadBadge.vue';
import { LEAD_CHANGED_EVENT } from './lead';

// "Ficha do lead" on the contact page: the summary (origin, owner, last
// message, values of the cards), what the team fills in (interest, estimated
// value, next step and expected close), the cards in the funnels and the
// history of situation and temperature. Shown only while the contact is a lead;
// the Lead switch above marks and unmarks it.
const props = defineProps({
  contactId: { type: [Number, String], required: true },
});

const { t, locale } = useI18n();
const { can } = usePolicy();
const { accountScopedRoute, isModuleOn } = useAccount();
const { originText, fieldText, valueText, lostReasonText, autoReasonText } =
  useLeadMark();

const record = ref(null);
const loadFailed = ref(false);
const isSaving = ref(false);
const form = reactive({
  interest: '',
  value: '',
  nextStep: '',
  nextStepAt: '',
  expectedCloseOn: '',
});

const canEdit = computed(() => can('contact_edit'));
const isModuleOnForLeads = computed(() => isModuleOn(FEATURE_FLAGS.CRM_LEADS));
const isLead = computed(() => !!record.value?.lead);

const fillForm = data => {
  form.interest = data.interest || '';
  form.value = centsToInput(data.estimated_value_cents, locale.value);
  form.nextStep = data.next_step || '';
  form.nextStepAt = toDateTimeInput(data.next_step_at);
  form.expectedCloseOn = data.expected_close_on || '';
};

const load = async () => {
  if (!isModuleOnForLeads.value) return;
  const requestedId = props.contactId;
  loadFailed.value = false;
  try {
    const { data } = await ContactAPI.getLead(requestedId, { details: true });
    if (requestedId !== props.contactId) return;
    record.value = data;
    if (data.lead) fillForm(data);
  } catch (_) {
    if (requestedId === props.contactId) loadFailed.value = true;
  }
};

// The Lead switch (or another tab) changed this lead.
const onLeadChanged = ({ contactId, source } = {}) => {
  if (source !== 'record' && String(contactId) === String(props.contactId)) {
    load();
  }
};

watch(
  () => props.contactId,
  () => {
    record.value = null;
    load();
  }
);
onMounted(() => {
  load();
  emitter.on(LEAD_CHANGED_EVENT, onLeadChanged);
});
onBeforeUnmount(() => emitter.off(LEAD_CHANGED_EVENT, onLeadChanged));

const valueCents = computed(() => parseMoneyToCents(form.value));
const valueError = computed(() =>
  Number.isNaN(valueCents.value) ? t('CRM_LEADS.RECORD.VALUE_INVALID') : ''
);
const textTooLong = text => text.trim().length > 255;
const interestError = computed(() =>
  textTooLong(form.interest) ? t('CRM_LEADS.RECORD.TEXT_TOO_LONG') : ''
);
const nextStepError = computed(() =>
  textTooLong(form.nextStep) ? t('CRM_LEADS.RECORD.TEXT_TOO_LONG') : ''
);
const isInvalid = computed(
  () => !!(valueError.value || interestError.value || nextStepError.value)
);

const isOverdue = computed(() => {
  if (!record.value || !form.nextStepAt) return false;
  const open = ['new', 'contacted', 'qualified'].includes(record.value.status);
  const at = new Date(fromDateTimeInput(form.nextStepAt));
  return open && at.getTime() < Date.now();
});

const save = async () => {
  if (isInvalid.value || isSaving.value) return;
  const requestedId = props.contactId;
  isSaving.value = true;
  try {
    const { data } = await ContactAPI.updateLead(requestedId, {
      interest: form.interest.trim(),
      estimated_value_cents: valueCents.value,
      next_step: form.nextStep.trim(),
      next_step_at: fromDateTimeInput(form.nextStepAt),
      expected_close_on: form.expectedCloseOn || null,
    });
    if (requestedId === props.contactId) {
      record.value = { ...record.value, ...data };
      fillForm(data);
    }
    emitter.emit(LEAD_CHANGED_EVENT, {
      contactId: requestedId,
      source: 'record',
    });
    useAlert(t('CRM_LEADS.RECORD.SAVED'));
  } catch (error) {
    useAlert(error?.response?.data?.message || t('CRM_LEADS.CONTACT.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const money = cents => formatCents(cents, locale.value);

const summary = computed(() => {
  const data = record.value;
  if (!data?.lead) return [];
  const totals = data.card_totals || { open: 0, won: 0 };
  return [
    {
      key: 'origin',
      label: t('CRM_LEADS.RECORD.ORIGIN'),
      value: originText(data.origin, data.origin_name),
    },
    {
      key: 'since',
      label: t('CRM_LEADS.RECORD.SINCE'),
      value: formatDateTime(locale.value, data.marked_at),
    },
    {
      key: 'owner',
      label: t('CRM_LEADS.RECORD.OWNER'),
      value: data.owner?.available_name || t('CRM_LEADS.RECORD.NO_OWNER'),
    },
    {
      key: 'last-message',
      label: t('CRM_LEADS.RECORD.LAST_MESSAGE'),
      value: data.last_contact_message_at
        ? formatDateTime(locale.value, data.last_contact_message_at)
        : t('CRM_LEADS.RECORD.NO_MESSAGE'),
    },
    {
      key: 'open-value',
      label: t('CRM_LEADS.RECORD.OPEN_VALUE'),
      value: money(totals.open),
    },
    {
      key: 'won-value',
      label: t('CRM_LEADS.RECORD.WON_VALUE'),
      value: money(totals.won),
    },
  ];
});

const cardRoute = card =>
  accountScopedRoute(ROUTES.TASK, {
    funnelId: card.funnel_id,
    taskId: card.id,
  });

const CARD_KIND_STYLES = {
  open: 'bg-n-alpha-2 text-n-slate-11',
  won: 'bg-n-teal-3 text-n-teal-11',
  lost: 'bg-n-ruby-3 text-n-ruby-11',
};

const changeWhy = change => {
  if (change.reason?.startsWith('auto_')) return autoReasonText(change.reason);
  const parts = [];
  if (change.field === 'status' && change.to === 'lost' && change.reason) {
    parts.push(lostReasonText(change.reason, change.reason_text));
  }
  if (change.task_title) {
    parts.push(t('CRM_LEADS.RECORD.BY_CARD', { title: change.task_title }));
  } else if (change.user_name) {
    parts.push(t('CRM_LEADS.RECORD.BY_PERSON', { name: change.user_name }));
  }
  return parts.join(' · ');
};

const history = computed(() =>
  (record.value?.history || []).map(change => ({
    id: change.id,
    title: t('CRM_LEADS.RECORD.CHANGE', {
      field: fieldText(change.field),
      from: valueText(change.field, change.from),
      to: valueText(change.field, change.to),
    }),
    why: changeWhy(change),
    at: formatDateTime(locale.value, change.changed_at),
  }))
);
</script>

<template>
  <section
    v-if="isModuleOnForLeads && (isLead || loadFailed)"
    class="flex flex-col w-full min-w-0 gap-5 p-4 border rounded-xl border-n-weak"
    data-testid="lead-record"
  >
    <header class="flex flex-col gap-1 min-w-0">
      <h6 class="text-base font-medium break-words text-n-slate-12">
        {{ t('CRM_LEADS.RECORD.TITLE') }}
      </h6>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CRM_LEADS.RECORD.DESCRIPTION') }}
      </p>
    </header>

    <div
      v-if="loadFailed"
      class="flex flex-wrap items-center gap-2 text-sm text-n-ruby-11"
      data-testid="lead-record-error"
    >
      <span class="min-w-0 break-words">
        {{ t('CRM_LEADS.RECORD.LOAD_ERROR') }}
      </span>
      <Button
        :label="t('CRM_LEADS.RECORD.RETRY')"
        size="xs"
        variant="link"
        @click="load"
      />
    </div>

    <template v-else>
      <div class="flex flex-wrap items-center gap-2">
        <LeadBadge field="status" :value="record.status" />
        <LeadBadge field="temperature" :value="record.temperature || ''" />
      </div>

      <dl
        class="grid grid-cols-1 m-0 sm:grid-cols-2 gap-x-6 gap-y-3"
        data-testid="lead-record-summary"
      >
        <div
          v-for="item in summary"
          :key="item.key"
          class="flex flex-col min-w-0 gap-0.5"
          :data-testid="`lead-record-${item.key}`"
        >
          <dt class="text-xs text-n-slate-11">{{ item.label }}</dt>
          <dd class="m-0 text-sm break-words text-n-slate-12">
            {{ item.value }}
          </dd>
        </div>
      </dl>

      <form
        class="flex flex-col gap-3 min-w-0"
        data-testid="lead-record-form"
        @submit.prevent="save"
      >
        <h6 class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEADS.RECORD.QUALIFICATION') }}
        </h6>
        <Input
          v-model="form.interest"
          data-testid="lead-record-interest"
          :label="t('CRM_LEADS.RECORD.INTEREST')"
          :placeholder="t('CRM_LEADS.RECORD.INTEREST_PLACEHOLDER')"
          :message="interestError"
          :message-type="interestError ? 'error' : 'info'"
          :disabled="!canEdit || isSaving"
        />
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <Input
            v-model="form.value"
            data-testid="lead-record-value"
            inputmode="decimal"
            :label="t('CRM_LEADS.RECORD.ESTIMATED_VALUE')"
            :placeholder="t('CRM_LEADS.RECORD.VALUE_PLACEHOLDER')"
            :message="valueError"
            :message-type="valueError ? 'error' : 'info'"
            :disabled="!canEdit || isSaving"
          />
          <Input
            v-model="form.expectedCloseOn"
            data-testid="lead-record-close"
            type="date"
            :label="t('CRM_LEADS.RECORD.EXPECTED_CLOSE')"
            :disabled="!canEdit || isSaving"
          />
        </div>
        <Input
          v-model="form.nextStep"
          data-testid="lead-record-next-step"
          :label="t('CRM_LEADS.RECORD.NEXT_STEP')"
          :placeholder="t('CRM_LEADS.RECORD.NEXT_STEP_PLACEHOLDER')"
          :message="nextStepError"
          :message-type="nextStepError ? 'error' : 'info'"
          :disabled="!canEdit || isSaving"
        />
        <Input
          v-model="form.nextStepAt"
          data-testid="lead-record-next-step-at"
          type="datetime-local"
          :label="t('CRM_LEADS.RECORD.NEXT_STEP_AT')"
          :message="isOverdue ? t('CRM_LEADS.RECORD.OVERDUE') : ''"
          :message-type="isOverdue ? 'error' : 'info'"
          :disabled="!canEdit || isSaving"
        />
        <div v-if="canEdit">
          <Button
            type="submit"
            size="sm"
            data-testid="lead-record-save"
            :label="t('CRM_LEADS.RECORD.SAVE')"
            :is-loading="isSaving"
            :disabled="isSaving || isInvalid"
          />
        </div>
      </form>

      <div class="flex flex-col gap-2 min-w-0" data-testid="lead-record-cards">
        <h6 class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEADS.RECORD.CARDS') }}
        </h6>
        <p
          v-if="!record.cards?.length"
          class="mb-0 text-sm break-words text-n-slate-11"
        >
          {{ t('CRM_LEADS.RECORD.NO_CARDS') }}
        </p>
        <ul v-else class="flex flex-col gap-1 p-0 m-0 list-none">
          <li
            v-for="card in record.cards"
            :key="card.id"
            class="flex flex-wrap items-center justify-between min-w-0 gap-x-3 gap-y-1 py-1.5"
          >
            <span class="flex flex-col min-w-0">
              <router-link
                :to="cardRoute(card)"
                class="text-sm font-medium break-words text-n-slate-12 hover:underline"
              >
                {{ card.title }}
              </router-link>
              <span class="text-xs break-words text-n-slate-11">
                {{ `${card.funnel_name} › ${card.stage_name}` }}
              </span>
            </span>
            <span class="flex items-center gap-2 shrink-0">
              <span
                v-if="card.value_cents !== null"
                class="text-sm tabular-nums text-n-slate-12"
              >
                {{ money(card.value_cents) }}
              </span>
              <span
                class="px-2 py-0.5 text-xs font-medium rounded-full whitespace-nowrap"
                :class="CARD_KIND_STYLES[card.stage_kind]"
              >
                {{
                  t(
                    `CRM_LEADS.RECORD.CARD_KIND.${card.stage_kind.toUpperCase()}`
                  )
                }}
              </span>
            </span>
          </li>
        </ul>
      </div>

      <div
        class="flex flex-col gap-2 min-w-0"
        data-testid="lead-record-history"
      >
        <h6 class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_LEADS.RECORD.HISTORY') }}
        </h6>
        <p
          v-if="!history.length"
          class="mb-0 text-sm break-words text-n-slate-11"
        >
          {{ t('CRM_LEADS.RECORD.NO_HISTORY') }}
        </p>
        <ol v-else class="flex flex-col gap-2 p-0 m-0 list-none">
          <li
            v-for="change in history"
            :key="change.id"
            class="flex flex-col min-w-0 ps-3 border-s-2 border-n-weak"
          >
            <span class="text-sm break-words text-n-slate-12">
              {{ change.title }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ [change.why, change.at].filter(Boolean).join(' · ') }}
            </span>
          </li>
        </ol>
      </div>
    </template>
  </section>
</template>
