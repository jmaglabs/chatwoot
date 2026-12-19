<script setup>
// Row of the Central de alertas: the AI spending of the month reached the alert
// share of the limit, or the limit ended and the AI stopped answering.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import { ROUTES } from '../aiAgents/helpers';
import { formatUsd } from '../../settings/crmAi/helpers';

const props = defineProps({
  alert: { type: Object, required: true },
  isBusy: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['acknowledge']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const isOpen = computed(() => props.alert.status === 'open');
const limitReached = computed(() => props.alert.percent >= 100);

const format = (value, options) =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), options).format(
    new Date(value)
  );

const formatDate = value =>
  format(value, { dateStyle: 'short', timeStyle: 'short' });

// A date without time: reading it in UTC keeps the month in every timezone.
const month = computed(() =>
  format(props.alert.month, { month: 'long', year: 'numeric', timeZone: 'UTC' })
);

const title = computed(() =>
  limitReached.value
    ? t('CRM_ALERTS.BUDGET.LIMIT_REACHED')
    : t('CRM_ALERTS.BUDGET.NEAR_LIMIT', { percent: props.alert.percent })
);

const statusLine = computed(() => {
  if (props.alert.acknowledged_by_name) {
    return t('CRM_ALERTS.BUDGET.SEEN_BY', {
      name: props.alert.acknowledged_by_name,
      date: formatDate(props.alert.acknowledged_at),
    });
  }
  return isOpen.value
    ? t('CRM_ALERTS.BUDGET.NOT_SEEN')
    : t('CRM_ALERTS.BUDGET.CLOSED');
});
</script>

<template>
  <span
    class="flex items-center justify-center rounded-lg size-8 shrink-0"
    :class="
      isOpen ? 'bg-n-amber-3 text-n-amber-11' : 'bg-n-alpha-2 text-n-slate-11'
    "
  >
    <span class="i-lucide-wallet size-4" />
  </span>
  <div class="flex flex-col grow shrink basis-56 min-w-0 gap-1">
    <span
      data-testid="crm-alert-type"
      class="self-start max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md bg-n-amber-3 text-n-amber-11"
    >
      {{ t('CRM_ALERTS.TYPES.BUDGET') }}
    </span>
    <p
      data-testid="crm-alert-summary"
      class="mb-0 text-sm font-medium break-words text-n-slate-12"
    >
      {{ title }}
    </p>
    <span class="text-xs break-words text-n-slate-11">
      {{
        t('CRM_ALERTS.BUDGET.SPENT', {
          spent: formatUsd(alert.spent_cents, locale),
          limit: formatUsd(alert.budget_cents, locale),
          month,
        })
      }}
      · {{ formatDate(alert.created_at) }}
    </span>
    <span
      data-testid="crm-alert-status"
      class="text-xs break-words text-n-slate-11"
    >
      {{ statusLine }}
    </span>
  </div>
  <div class="flex flex-wrap items-center gap-2 ms-11 sm:ms-0">
    <Button
      v-if="isOpen"
      data-testid="crm-alert-budget-seen"
      :label="t('CRM_ALERTS.BUDGET.ACKNOWLEDGE')"
      size="sm"
      type="button"
      :is-loading="isBusy"
      :disabled="disabled"
      @click="emit('acknowledge')"
    />
    <router-link
      data-testid="crm-alert-budget-costs"
      :to="accountScopedRoute(ROUTES.USAGE)"
      class="inline-flex items-center h-8 px-3 text-sm font-medium rounded-lg bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3"
    >
      {{ t('CRM_ALERTS.BUDGET.SEE_COSTS') }}
    </router-link>
  </div>
</template>
