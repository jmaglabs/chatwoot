<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import CrmAdsAPI from 'dashboard/api/crmAds';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import AdPicture from './AdPicture.vue';
import { joinWithDot, useAdLabels } from './useAdLabels';
import {
  DEFAULT_PERIOD,
  PERIOD_DAYS,
  conversionPercent,
  periodParams,
  platformIcon,
} from './helpers';

const SORTS = ['recent', 'clicks'];

const { t, locale } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const { adTitle, adSource } = useAdLabels();

const days = ref(DEFAULT_PERIOD);
const sort = ref('recent');
const ads = ref([]);
const totals = ref(null);
const nextPage = ref(null);
const loadError = ref(false);

const periodLabels = computed(() => ({
  7: t('CRM_ADS.PERIODS.DAYS_7'),
  30: t('CRM_ADS.PERIODS.DAYS_30'),
  90: t('CRM_ADS.PERIODS.DAYS_90'),
  0: t('CRM_ADS.PERIODS.ALL'),
}));
const periodTabs = computed(() =>
  PERIOD_DAYS.map(key => ({ key, label: periodLabels.value[key] }))
);
const sortTabs = computed(() => [
  { key: 'recent', label: t('CRM_ADS.SORT.RECENT') },
  { key: 'clicks', label: t('CRM_ADS.SORT.CLICKS') },
]);

const totalCards = computed(() => {
  if (!totals.value) return [];
  return [
    { key: 'ads', label: t('CRM_ADS.TOTALS.ADS'), value: totals.value.ads },
    {
      key: 'clicks',
      label: t('CRM_ADS.TOTALS.CLICKS'),
      value: totals.value.clicks,
    },
    {
      key: 'leads',
      label: t('CRM_ADS.TOTALS.LEADS'),
      value: totals.value.leads,
    },
    {
      key: 'won',
      label: t('CRM_ADS.TOTALS.WON'),
      value: totals.value.won,
      hint: t('CRM_ADS.CONVERSION_OF', {
        percent: conversionPercent(totals.value),
      }),
    },
  ];
});

const rowMetrics = ad => [
  {
    key: 'clicks',
    label: t('CRM_ADS.METRICS.CLICKS'),
    value: ad.metrics.clicks,
  },
  { key: 'leads', label: t('CRM_ADS.METRICS.LEADS'), value: ad.metrics.leads },
  { key: 'won', label: t('CRM_ADS.METRICS.WON'), value: ad.metrics.won },
  {
    key: 'conversion',
    label: t('CRM_ADS.METRICS.CONVERSION'),
    value: `${conversionPercent(ad.metrics)}%`,
  },
];

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
    })
);
const formatDate = value => dateFormat.value.format(new Date(value));

async function load(page = 1) {
  loadError.value = false;
  if (page === 1) {
    ads.value = [];
    nextPage.value = null;
  }
  try {
    const response = await run(signal =>
      CrmAdsAPI.list(
        { ...periodParams(days.value), sort: sort.value, page },
        signal
      )
    );
    if (!response) return;
    const items = new Map(ads.value.map(ad => [ad.id, ad]));
    response.data.payload.forEach(ad => items.set(ad.id, ad));
    ads.value = [...items.values()];
    totals.value = response.data.totals;
    nextPage.value = response.data.next_page;
  } catch {
    loadError.value = true;
  }
}

watch([accountId, days, sort], () => load(), { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_ADS.TITLE')"
    :description="t('CRM_ADS.DESCRIPTION')"
  >
    <template #tabs>
      <slot name="views" />
      <TabBar
        :tabs="periodTabs"
        :initial-active-tab="PERIOD_DAYS.indexOf(days)"
        @tab-changed="days = $event.key"
      />
      <TabBar
        :tabs="sortTabs"
        :initial-active-tab="SORTS.indexOf(sort)"
        @tab-changed="sort = $event.key"
      />
    </template>

    <slot name="notice" />
    <dl
      v-if="totalCards.length"
      class="grid grid-cols-2 gap-3 m-0 sm:grid-cols-4"
      data-testid="ads-totals"
    >
      <div
        v-for="card in totalCards"
        :key="card.key"
        class="flex flex-col gap-1 p-3 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      >
        <dt class="text-sm text-n-slate-11">{{ card.label }}</dt>
        <dd class="m-0 text-heading-2 text-n-slate-12 tabular-nums">
          {{ card.value }}
        </dd>
        <span v-if="card.hint" class="text-xs text-n-slate-11">
          {{ card.hint }}
        </span>
      </div>
    </dl>

    <ul v-if="ads.length" class="flex flex-col gap-2 p-0 m-0 list-none">
      <li v-for="ad in ads" :key="ad.id">
        <RouterLink
          :to="accountScopedRoute('crm_ad', { adId: ad.id })"
          class="flex flex-col gap-3 p-3 no-underline rounded-xl sm:flex-row sm:items-center bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container hover:bg-n-alpha-1 text-n-slate-12"
          data-testid="ad-row"
        >
          <div class="flex items-start flex-1 min-w-0 gap-3">
            <AdPicture
              :src="ad.picture_url"
              class="flex-shrink-0 rounded-lg size-14"
            />
            <div class="flex flex-col min-w-0 gap-0.5">
              <span
                class="flex items-center gap-1 text-xs font-medium text-n-slate-11"
              >
                <span
                  :class="platformIcon(ad.platform)"
                  class="flex-shrink-0 size-3.5"
                />
                {{ adSource(ad) }}
              </span>
              <span class="font-medium break-words line-clamp-2">
                {{ adTitle(ad) }}
              </span>
              <span class="text-xs break-all text-n-slate-11">
                {{
                  joinWithDot(
                    t('CRM_ADS.AD_ID', { id: ad.source_id }),
                    t('CRM_ADS.LAST_CLICK', {
                      date: formatDate(ad.last_seen_at),
                    })
                  )
                }}
              </span>
            </div>
          </div>
          <dl class="grid flex-shrink-0 grid-cols-4 gap-3 m-0 sm:w-80">
            <div
              v-for="metric in rowMetrics(ad)"
              :key="metric.key"
              class="flex flex-col min-w-0"
            >
              <dt class="text-xs truncate text-n-slate-11">
                {{ metric.label }}
              </dt>
              <dd class="m-0 font-medium tabular-nums">{{ metric.value }}</dd>
            </div>
          </dl>
        </RouterLink>
      </li>
    </ul>

    <Spinner v-if="isPending" class="self-center" />
    <template v-else-if="loadError">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ADS.ERROR') }}
      </p>
      <Button :label="t('CRM_ADS.RETRY')" class="self-start" @click="load()" />
    </template>
    <CrmEmptyState
      v-else-if="!ads.length"
      icon="i-lucide-badge-dollar-sign"
      :title="days ? t('CRM_ADS.EMPTY_PERIOD') : t('CRM_ADS.EMPTY')"
      :hint="t('CRM_ADS.EMPTY_HINT')"
    />
    <Button
      v-else-if="nextPage"
      :label="t('CRM_ADS.MORE')"
      variant="ghost"
      class="self-center"
      @click="load(nextPage)"
    />
    <p class="mb-0 text-xs text-n-slate-11">{{ t('CRM_ADS.META_NOTE') }}</p>
  </CrmPageLayout>
</template>
