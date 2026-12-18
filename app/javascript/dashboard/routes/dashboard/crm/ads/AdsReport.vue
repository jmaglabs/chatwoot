<script setup>
// What the ads cost and what came back: totals, chart and campaigns of one
// currency. The API only answers to administrators (Crm::Ads::Report).
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { downloadCsvFile } from 'dashboard/helper/downloadHelper';
import CrmAdsAPI from 'dashboard/api/crmAds';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import ReportDailyChart from '../../settings/reports/components/sections/ReportDailyChart.vue';
import ReportStatCards from '../../settings/reports/components/sections/ReportStatCards.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import AdsReportNode from './AdsReportNode.vue';
import {
  MAX_DAILY_BARS,
  chartDays,
  formatCount,
  formatMoney,
  formatReturn,
  formatShortNumber,
} from './helpers';

const emit = defineEmits(['noAdAccounts']);

const PERIODS = [7, 30, 90, 'custom'];
const CAMPAIGNS_STEP = 20;

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();

const period = ref(30);
const from = ref('');
const to = ref('');
const platform = ref('');
const adAccountId = ref(0);
const currency = ref('');
const report = ref(null);
const loadError = ref(false);
const isExporting = ref(false);
const shownCampaigns = ref(CAMPAIGNS_STEP);

const periodTabs = computed(() => [
  { key: 7, label: t('CRM_ADS.PERIODS.DAYS_7') },
  { key: 30, label: t('CRM_ADS.PERIODS.DAYS_30') },
  { key: 90, label: t('CRM_ADS.PERIODS.DAYS_90') },
  { key: 'custom', label: t('CRM_ADS.REPORT.CUSTOM') },
]);

const params = computed(() => ({
  ...(period.value === 'custom'
    ? { from: from.value, to: to.value }
    : { days: period.value }),
  ...(platform.value ? { platform: platform.value } : {}),
  ...(adAccountId.value ? { ad_account_id: adAccountId.value } : {}),
  ...(currency.value && !adAccountId.value ? { currency: currency.value } : {}),
}));

// Only when the account has ad accounts of more than one platform.
const platformTabs = computed(() => {
  const platforms = report.value?.platforms || [];
  if (platforms.length < 2) return [];
  return [
    { key: '', label: t('CRM_ADS.REPORT.ALL_PLATFORMS') },
    ...platforms.map(key => ({
      key,
      label: t(`CRM_ADS.REPORT.PLATFORM_NAMES.${key}`),
    })),
  ];
});

const adAccounts = computed(() => report.value?.ad_accounts || []);
const accountOptions = computed(() => [
  { value: 0, label: t('CRM_ADS.REPORT.ALL_ACCOUNTS') },
  ...adAccounts.value.map(({ id, name }) => ({ value: id, label: name })),
]);
const currencyTabs = computed(() =>
  (report.value?.currencies || []).map(key => ({ key, label: key }))
);
// The ad accounts behind the numbers on the screen.
const shownAccounts = computed(() =>
  adAccounts.value.filter(account =>
    report.value.ad_account_id
      ? account.id === report.value.ad_account_id
      : account.currency === report.value.currency
  )
);

const formatDay = value =>
  formatReportDate(new Date(`${value}T12:00:00`), locale.value);
const formatTime = value =>
  formatReportDate(new Date(value), locale.value, 'shortDateTime');

// The oldest reading: every account on the screen is at least this recent.
const updatedText = computed(() => {
  const active = shownAccounts.value.filter(account => account.enabled);
  const times = (active.length ? active : shownAccounts.value).map(
    account => account.last_synced_at
  );
  if (!times.length || times.some(time => !time))
    return t('CRM_ADS.REPORT.NEVER_UPDATED');
  const oldest = times.sort((a, b) => new Date(a) - new Date(b))[0];
  return t('CRM_ADS.REPORT.UPDATED_AT', { date: formatTime(oldest) });
});

// The API covers up to 366 days: say which ones when it had to cut.
const cutPeriodText = computed(() => {
  if (period.value !== 'custom' || isPending.value) return '';
  const asked = [from.value, to.value].sort()[0];
  return report.value.from > asked
    ? t('CRM_ADS.REPORT.CUT_PERIOD', {
        from: formatDay(report.value.from),
        to: formatDay(report.value.to),
      })
    : '';
});

// Notes that name who answered: Meta or Google.
const platformNote = (account, key, texts) =>
  account.platform === 'google'
    ? t(`CRM_ADS.REPORT.GOOGLE_NOTES.${key}`, texts)
    : t(`CRM_ADS.REPORT.NOTES.${key}`, texts);

const statusNote = account => {
  const name = { name: account.name };
  if (!account.enabled) return t('CRM_ADS.REPORT.NOTES.DISABLED', name);
  const notes = {
    waiting: () => platformNote(account, 'WAITING', name),
    access_lost: () => platformNote(account, 'ACCESS_LOST', name),
    error: () => platformNote(account, 'ERROR', name),
    pending: () => t('CRM_ADS.REPORT.NOTES.PENDING', name),
  };
  return notes[account.sync_status]?.();
};

const accountNotes = computed(() =>
  shownAccounts.value.flatMap(account =>
    [
      statusNote(account),
      account.history_from &&
        account.history_from > report.value.from &&
        t('CRM_ADS.REPORT.NOTES.HISTORY', {
          name: account.name,
          date: formatDay(account.history_from),
        }),
      account.time_zone_differs &&
        platformNote(account, 'TIME_ZONE', {
          name: account.name,
          zone: account.time_zone,
        }),
    ].filter(Boolean)
  )
);

const money = value =>
  value === null
    ? t('CRM_ADS.REPORT.EMPTY_VALUE')
    : formatMoney(value, report.value.currency, locale.value);

const count = value => formatCount(value, locale.value);

const totalCards = computed(() => {
  const totals = report.value.totals;
  return [
    ['spend', t('CRM_ADS.REPORT.SPEND'), money(totals.spend)],
    ['revenue', t('CRM_ADS.REPORT.REVENUE'), money(totals.revenue)],
    [
      'return',
      t('CRM_ADS.REPORT.RETURN'),
      totals.return === null
        ? t('CRM_ADS.REPORT.EMPTY_VALUE')
        : formatReturn(totals.return, locale.value),
      t('CRM_ADS.REPORT.RETURN_HINT'),
    ],
    [
      'conversations',
      t('CRM_ADS.REPORT.CONVERSATIONS'),
      count(totals.conversations),
    ],
    ['leads', t('CRM_ADS.REPORT.LEADS'), count(totals.leads)],
    [
      'sales',
      t('CRM_ADS.REPORT.SALES'),
      count(totals.sales),
      totals.sales_without_value
        ? t('CRM_ADS.REPORT.NO_VALUE_HINT', {
            count: totals.sales_without_value,
          })
        : '',
    ],
    [
      'cost_per_conversation',
      t('CRM_ADS.REPORT.COST_PER_CONVERSATION'),
      money(totals.cost_per_conversation),
    ],
    [
      'cost_per_lead',
      t('CRM_ADS.REPORT.COST_PER_LEAD'),
      money(totals.cost_per_lead),
    ],
    [
      'cost_per_sale',
      t('CRM_ADS.REPORT.COST_PER_SALE'),
      money(totals.cost_per_sale),
    ],
  ].map(([key, label, value, hint]) => ({ key, label, value, hint }));
});

const chartSeries = computed(() => [
  {
    id: 'spend',
    label: t('CRM_ADS.REPORT.SPEND'),
    color: 'rgb(var(--amber-9))',
  },
  {
    id: 'revenue',
    label: t('CRM_ADS.REPORT.REVENUE'),
    color: 'rgb(var(--teal-9))',
  },
]);
// Short on the axis, full amount over a bar.
const chartValue = (value, point) =>
  point ? money(value) : formatShortNumber(value, locale.value);
const chartTitle = computed(() =>
  report.value.daily.length > MAX_DAILY_BARS
    ? t('CRM_ADS.REPORT.WEEKLY')
    : t('CRM_ADS.REPORT.DAILY')
);

const campaigns = computed(() =>
  report.value.campaigns.slice(0, shownCampaigns.value)
);

const unlinkedMetrics = ad => [
  ['conversations', t('CRM_ADS.REPORT.CONVERSATIONS'), count(ad.conversations)],
  ['leads', t('CRM_ADS.REPORT.LEADS'), count(ad.leads)],
  ['sales', t('CRM_ADS.REPORT.SALES'), count(ad.sales)],
  ['revenue', t('CRM_ADS.REPORT.REVENUE'), money(ad.revenue)],
];

async function load() {
  if (period.value === 'custom' && !(from.value && to.value)) return;
  loadError.value = false;
  try {
    const response = await run(signal =>
      CrmAdsAPI.report(params.value, signal)
    );
    if (!response) return;
    if (!response.data.ad_accounts.length) {
      emit('noAdAccounts');
      return;
    }
    report.value = response.data;
    shownCampaigns.value = CAMPAIGNS_STEP;
  } catch {
    // Old numbers under the new period would read as the new period.
    report.value = null;
    loadError.value = true;
  }
}

function changePlatform({ key }) {
  platform.value = key;
  adAccountId.value = 0;
}

function changePeriod({ key }) {
  if (key === 'custom' && report.value) {
    from.value = report.value.from;
    to.value = report.value.to;
  }
  period.value = key;
}

async function exportCsv() {
  isExporting.value = true;
  try {
    const { data } = await CrmAdsAPI.reportCsv(params.value);
    const name = t('CRM_ADS.REPORT.FILE_NAME');
    const { from: first, to: last } = report.value;
    downloadCsvFile(`${name}-${first}-${last}.csv`, data);
  } catch {
    useAlert(t('CRM_ADS.REPORT.EXPORT_ERROR'));
  } finally {
    isExporting.value = false;
  }
}

watch(params, load, { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_ADS.TITLE')"
    :description="t('CRM_ADS.REPORT.DESCRIPTION')"
  >
    <template #tabs>
      <slot name="views" />
      <TabBar
        :tabs="periodTabs"
        :initial-active-tab="PERIODS.indexOf(period)"
        class="[&>button]:px-3"
        data-testid="ads-periods"
        @tab-changed="changePeriod"
      />
    </template>
    <template v-if="report" #actions>
      <Button
        :label="t('CRM_ADS.REPORT.EXPORT')"
        icon="i-lucide-download"
        variant="faded"
        color="slate"
        size="sm"
        :is-loading="isExporting"
        data-testid="ads-export"
        @click="exportCsv"
      />
    </template>

    <div
      v-if="period === 'custom' || adAccounts.length > 1 || platformTabs.length"
      class="flex flex-wrap items-end gap-3"
    >
      <template v-if="period === 'custom'">
        <Input
          v-model="from"
          type="date"
          :label="t('CRM_ADS.REPORT.FROM')"
          :max="to"
          data-testid="ads-from"
        />
        <Input
          v-model="to"
          type="date"
          :label="t('CRM_ADS.REPORT.TO')"
          :min="from"
          data-testid="ads-to"
        />
      </template>
      <TabBar
        v-if="platformTabs.length"
        :tabs="platformTabs"
        :initial-active-tab="
          platformTabs.findIndex(tab => tab.key === platform)
        "
        :aria-label="t('CRM_ADS.REPORT.PLATFORM')"
        data-testid="ads-platform"
        @tab-changed="changePlatform"
      />
      <Select
        v-if="adAccounts.length > 1"
        v-model="adAccountId"
        :options="accountOptions"
        :aria-label="t('CRM_ADS.REPORT.AD_ACCOUNT')"
        class="max-w-full [&>select]:max-w-full [&>select]:text-ellipsis"
        data-testid="ads-account"
      />
      <TabBar
        v-if="currencyTabs.length > 1 && !adAccountId"
        :tabs="currencyTabs"
        :initial-active-tab="report.currencies.indexOf(report.currency)"
        data-testid="ads-currency"
        @tab-changed="currency = $event.key"
      />
    </div>

    <template v-if="report">
      <p
        v-if="cutPeriodText"
        role="status"
        class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-11"
        data-testid="ads-cut-period"
      >
        {{ cutPeriodText }}
      </p>
      <div class="flex flex-col gap-1 text-xs break-words text-n-slate-11">
        <p class="mb-0" data-testid="ads-updated">{{ updatedText }}</p>
        <p v-for="note in accountNotes" :key="note" class="mb-0">{{ note }}</p>
      </div>

      <ReportStatCards
        :cards="totalCards"
        columns="max-[359px]:grid-cols-1 sm:grid-cols-3"
        data-testid="ads-report-totals"
      />
      <p
        v-if="report.totals.sales_other_currency"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{
          t('CRM_ADS.REPORT.NOTES.OTHER_CURRENCY', {
            count: report.totals.sales_other_currency,
          })
        }}
      </p>

      <ReportDailyChart
        :title="chartTitle"
        :series="chartSeries"
        :daily="chartDays(report.daily)"
        :format-value="chartValue"
      />

      <section v-if="campaigns.length" class="flex flex-col min-w-0 gap-2">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_ADS.REPORT.CAMPAIGNS') }}
        </h2>
        <AdsReportNode
          v-for="campaign in campaigns"
          :key="`${campaign.platform}-${campaign.id}`"
          :node="campaign"
          :platform="campaign.platform"
          :shows-platform="platformTabs.length > 0"
          :currency="report.currency"
        />
        <Button
          v-if="report.campaigns.length > shownCampaigns"
          :label="t('CRM_ADS.REPORT.MORE')"
          variant="ghost"
          class="self-center"
          @click="shownCampaigns += CAMPAIGNS_STEP"
        />
      </section>
      <CrmEmptyState
        v-else
        icon="i-lucide-badge-dollar-sign"
        :title="t('CRM_ADS.REPORT.EMPTY')"
      />

      <section
        v-if="report.unlinked"
        class="flex flex-col min-w-0 gap-2"
        data-testid="ads-unlinked"
      >
        <h2 class="mb-0 text-base font-medium break-words text-n-slate-12">
          {{ t('CRM_ADS.REPORT.UNLINKED') }}
        </h2>
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_ADS.REPORT.UNLINKED_HINT') }}
        </p>
        <ul
          class="flex flex-col p-0 m-0 list-none divide-y rounded-xl divide-n-weak bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        >
          <li
            v-for="ad in report.unlinked.ads"
            :key="ad.id"
            class="flex flex-col min-w-0 gap-2 p-3 sm:flex-row sm:items-center sm:justify-between"
          >
            <RouterLink
              :to="accountScopedRoute('crm_ad', { adId: ad.crm_ad_id })"
              class="min-w-0 text-sm font-medium text-n-slate-12 hover:underline [overflow-wrap:anywhere]"
            >
              {{ ad.name || t('CRM_ADS.NO_TITLE') }}
            </RouterLink>
            <dl
              class="grid flex-shrink-0 grid-cols-2 gap-3 m-0 sm:grid-cols-4 sm:w-[28rem]"
            >
              <div
                v-for="[key, label, value] in unlinkedMetrics(ad)"
                :key="key"
                class="flex flex-col min-w-0"
              >
                <dt class="text-xs break-words text-n-slate-11">{{ label }}</dt>
                <dd class="m-0 text-sm font-medium break-words tabular-nums">
                  {{ value }}
                </dd>
              </div>
            </dl>
          </li>
        </ul>
      </section>
      <p class="mb-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_ADS.REPORT.NOTES.RULE') }}
      </p>
    </template>

    <Spinner v-if="isPending && !report" class="self-center" />
    <template v-else-if="loadError">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ADS.ERROR') }}
      </p>
      <Button :label="t('CRM_ADS.RETRY')" class="self-start" @click="load()" />
    </template>
  </CrmPageLayout>
</template>
