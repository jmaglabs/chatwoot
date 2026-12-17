<script setup>
import { computed, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import CrmAdsAPI from 'dashboard/api/crmAds';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import AdPicture from './AdPicture.vue';
import { joinWithDot, useAdLabels } from './useAdLabels';
import {
  DEFAULT_PERIOD,
  PERIOD_DAYS,
  browserTimeZone,
  conversionPercent,
  periodParams,
  platformIcon,
  safeLink,
} from './helpers';

const { t, locale } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const { adTitle, adSource } = useAdLabels();

const days = ref(DEFAULT_PERIOD);
const ad = ref(null);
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

const adLink = computed(() => safeLink(ad.value?.source_url));

// Each step of the way, as a share of the conversations of the period.
const funnelSteps = computed(() => {
  const metrics = ad.value?.metrics;
  if (!metrics) return [];
  const base = Math.max(metrics.clicks, 1);
  return [
    ['CLICKS', metrics.clicks],
    ['CONTACTS', metrics.contacts],
    ['ANSWERED', metrics.answered],
    ['LEADS', metrics.leads],
    ['DEALS', metrics.deals],
    ['WON', metrics.won],
  ].map(([key, value]) => ({
    key,
    value,
    width: `${Math.round((value / base) * 100)}%`,
  }));
});

const stepTexts = computed(() => ({
  CLICKS: [t('CRM_ADS.METRICS.CLICKS'), t('CRM_ADS.METRIC_HINTS.CLICKS')],
  CONTACTS: [t('CRM_ADS.METRICS.CONTACTS'), t('CRM_ADS.METRIC_HINTS.CONTACTS')],
  ANSWERED: [t('CRM_ADS.METRICS.ANSWERED'), t('CRM_ADS.METRIC_HINTS.ANSWERED')],
  LEADS: [t('CRM_ADS.METRICS.LEADS'), t('CRM_ADS.METRIC_HINTS.LEADS')],
  DEALS: [t('CRM_ADS.METRICS.DEALS'), t('CRM_ADS.METRIC_HINTS.DEALS')],
  WON: [t('CRM_ADS.METRICS.WON'), t('CRM_ADS.METRIC_HINTS.WON')],
}));

const dailyMax = computed(() =>
  Math.max(1, ...(ad.value?.daily || []).map(day => day.clicks))
);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
    })
);
const dateTimeFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const formatDate = value => dateFormat.value.format(new Date(value));
const formatDay = value =>
  dateFormat.value.format(new Date(`${value}T12:00:00`));

async function load() {
  loadError.value = false;
  try {
    const response = await run(signal =>
      CrmAdsAPI.find(
        route.params.adId,
        { ...periodParams(days.value), time_zone: browserTimeZone() },
        signal
      )
    );
    if (response) ad.value = response.data;
  } catch {
    loadError.value = true;
  }
}

watch([() => route.params.adId, days], () => load(), { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="ad ? adTitle(ad) : t('CRM_ADS.TITLE')"
    :back-url="accountScopedRoute('crm_ads')"
    :back-label="t('CRM_ADS.BACK')"
  >
    <template #tabs>
      <TabBar
        :tabs="periodTabs"
        :initial-active-tab="PERIOD_DAYS.indexOf(days)"
        @tab-changed="days = $event.key"
      />
    </template>

    <template v-if="ad">
      <section
        class="flex flex-col gap-4 p-4 rounded-xl sm:flex-row bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      >
        <AdPicture
          :src="ad.picture_url"
          class="flex-shrink-0 w-full h-40 rounded-lg sm:w-56"
        />
        <div class="flex flex-col min-w-0 gap-1.5">
          <span
            class="flex items-center gap-1 text-xs font-medium text-n-slate-11"
          >
            <span
              :class="platformIcon(ad.platform)"
              class="flex-shrink-0 size-3.5"
            />
            {{ adSource(ad) }}
          </span>
          <p
            v-if="ad.body"
            class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12 line-clamp-6"
          >
            {{ ad.body }}
          </p>
          <span class="text-xs break-all text-n-slate-11">
            {{ t('CRM_ADS.AD_ID', { id: ad.source_id }) }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{
              joinWithDot(
                t('CRM_ADS.FIRST_CLICK', {
                  date: formatDate(ad.first_seen_at),
                }),
                t('CRM_ADS.LAST_CLICK', { date: formatDate(ad.last_seen_at) })
              )
            }}
          </span>
          <a
            v-if="adLink"
            :href="adLink"
            target="_blank"
            rel="noopener noreferrer"
            class="self-start text-sm text-n-blue-11 hover:underline"
          >
            {{ t('CRM_ADS.OPEN_AD') }}
          </a>
        </div>
      </section>

      <section class="flex flex-col gap-3">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_ADS.FUNNEL') }}
        </h2>
        <p class="mb-0 text-sm text-n-slate-11">
          {{
            t('CRM_ADS.CONVERSION_OF', {
              percent: conversionPercent(ad.metrics),
            })
          }}
        </p>
        <ul class="flex flex-col gap-2 p-0 m-0 list-none">
          <li
            v-for="step in funnelSteps"
            :key="step.key"
            class="grid items-center grid-cols-[7rem_1fr_3rem] gap-3"
            :title="stepTexts[step.key][1]"
            :data-testid="`ad-step-${step.key}`"
          >
            <span class="text-sm truncate text-n-slate-11">
              {{ stepTexts[step.key][0] }}
            </span>
            <span class="h-2 overflow-hidden rounded-full bg-n-alpha-2">
              <span
                class="block h-full rounded-full bg-n-blue-9"
                :style="{ width: step.width }"
              />
            </span>
            <span class="text-sm font-medium text-end tabular-nums">
              {{ step.value }}
            </span>
          </li>
        </ul>
      </section>

      <section class="flex flex-col gap-2">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_ADS.DAILY') }}
        </h2>
        <div
          class="flex items-end h-24 gap-px p-2 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
          data-testid="ad-daily"
        >
          <span
            v-for="day in ad.daily"
            :key="day.date"
            class="flex-1 rounded-sm min-h-px"
            :class="day.clicks ? 'bg-n-blue-9' : 'bg-n-alpha-2'"
            :style="{ height: `${(day.clicks / dailyMax) * 100}%` }"
            :title="
              t('CRM_ADS.DAILY_DAY', {
                date: formatDay(day.date),
                count: day.clicks,
              })
            "
          />
        </div>
      </section>

      <section v-if="ad.clicks.length" class="flex flex-col gap-2">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_ADS.RECENT') }}
        </h2>
        <ul
          class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        >
          <li
            v-for="click in ad.clicks"
            :key="click.id"
            class="flex items-center justify-between gap-3 px-3 py-2"
          >
            <RouterLink
              v-if="click.conversation_id"
              :to="
                accountScopedRoute('inbox_conversation', {
                  conversation_id: click.conversation_id,
                })
              "
              class="min-w-0 text-sm font-medium truncate text-n-slate-12 hover:underline"
            >
              {{ click.contact_name || t('CRM_ADS.UNKNOWN_CONTACT') }}
            </RouterLink>
            <span v-else class="min-w-0 text-sm truncate text-n-slate-11">
              {{ click.contact_name || t('CRM_ADS.UNKNOWN_CONTACT') }}
            </span>
            <span class="flex items-center flex-shrink-0 gap-2">
              <span
                v-if="click.lead"
                class="px-1.5 py-0.5 text-xs rounded-md bg-n-blue-3 text-n-blue-11"
              >
                {{ t('CRM_ADS.LEAD') }}
              </span>
              <span class="text-xs text-n-slate-11 tabular-nums">
                {{ dateTimeFormat.format(new Date(click.clicked_at)) }}
              </span>
            </span>
          </li>
        </ul>
      </section>
      <p class="mb-0 text-xs text-n-slate-11">{{ t('CRM_ADS.META_NOTE') }}</p>
    </template>

    <Spinner v-if="isPending" class="self-center" />
    <template v-else-if="loadError">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ADS.ERROR') }}
      </p>
      <Button :label="t('CRM_ADS.RETRY')" class="self-start" @click="load()" />
    </template>
  </CrmPageLayout>
</template>
