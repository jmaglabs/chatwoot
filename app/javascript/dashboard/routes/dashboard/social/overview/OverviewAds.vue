<script setup>
// The ads of the period: the conversations they brought and, with an ad
// account connected, what was spent and what each conversation cost. The
// numbers are the ones of the ads report.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import {
  formatCount,
  formatMoney,
  formatShortNumber,
} from '../../crm/ads/helpers';
import { COLORS, tileOf, timeChart } from './overview';
import OverviewBlock from './OverviewBlock.vue';
import OverviewChart from './OverviewChart.vue';
import OverviewStats from './OverviewStats.vue';

const props = defineProps({
  ads: { type: Object, required: true }, // the block of the API
  days: { type: Number, required: true },
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const count = value => formatCount(value, locale.value);
const money = value => formatMoney(value, props.ads.currency, locale.value);
const shortNumber = value => formatShortNumber(value, locale.value);

const tiles = computed(() => {
  const { ads } = props;
  const conversations = tileOf(
    'CONVERSATIONS',
    t('SOCIAL_OVERVIEW.ADS.STATS.CONVERSATIONS'),
    ads.conversations,
    count
  );
  if (!ads.connected) return [conversations];

  // The cost only counts the conversations of the connected ad accounts.
  const linked = ads.linked_conversations.value;
  return [
    conversations,
    {
      // Spending more or less is a choice: the move takes no side.
      ...tileOf(
        'SPEND',
        t('SOCIAL_OVERVIEW.ADS.STATS.SPEND'),
        ads.spend,
        money,
        { neutral: true }
      ),
      wide: true,
    },
    tileOf(
      'IMPRESSIONS',
      t('SOCIAL_OVERVIEW.ADS.STATS.IMPRESSIONS'),
      ads.impressions,
      count
    ),
    tileOf('CLICKS', t('SOCIAL_OVERVIEW.ADS.STATS.CLICKS'), ads.clicks, count),
    {
      ...tileOf(
        'COST',
        t('SOCIAL_OVERVIEW.ADS.STATS.COST'),
        ads.cost_per_conversation,
        money,
        { lowerIsBetter: true }
      ),
      wide: true,
      hints:
        linked && linked !== ads.conversations.value
          ? [
              t(
                'SOCIAL_OVERVIEW.ADS.STATS.COST_HINT',
                { count: count(linked) },
                linked
              ),
            ]
          : [],
    },
  ];
});

// The amounts are of one currency; the others stay in the ads report.
const otherCurrencies = computed(() =>
  (props.ads.currencies || []).filter(
    currency => currency !== props.ads.currency
  )
);

const spendChart = computed(() => {
  if (!props.ads.connected) return null;
  const chart = timeChart(
    props.ads.daily,
    [
      {
        id: 'spend',
        label: t('SOCIAL_OVERVIEW.ADS.SPEND_CHART.SERIES'),
        color: COLORS.spend,
        value: day => day.spend,
      },
    ],
    locale.value
  );
  return (
    chart && {
      chart,
      title: chart.weekly
        ? t('SOCIAL_OVERVIEW.ADS.SPEND_CHART.WEEK')
        : t('SOCIAL_OVERVIEW.ADS.SPEND_CHART.DAY'),
      note: t('SOCIAL_OVERVIEW.ADS.SPEND_CHART.PEAK', {
        when: chart.peak.label,
        value: money(chart.peak.value),
      }),
    }
  );
});

const conversationsChart = computed(() => {
  const chart = timeChart(
    props.ads.daily,
    [
      {
        id: 'conversations',
        label: t('SOCIAL_OVERVIEW.ADS.CONVERSATIONS_CHART.SERIES'),
        color: COLORS.conversations,
        value: day => day.conversations,
      },
    ],
    locale.value
  );
  return (
    chart && {
      chart,
      title: chart.weekly
        ? t('SOCIAL_OVERVIEW.ADS.CONVERSATIONS_CHART.WEEK')
        : t('SOCIAL_OVERVIEW.ADS.CONVERSATIONS_CHART.DAY'),
      note: t('SOCIAL_OVERVIEW.ADS.CONVERSATIONS_CHART.PEAK', {
        when: chart.peak.label,
        value: count(chart.peak.value),
      }),
    }
  );
});
</script>

<template>
  <OverviewBlock
    :title="t('SOCIAL_OVERVIEW.ADS.TITLE')"
    icon="i-lucide-megaphone"
    :hint="ads.connected ? '' : t('SOCIAL_OVERVIEW.ADS.ONLY_CONVERSATIONS')"
    :to="wayTo('crm_ads')"
    :link-label="t('SOCIAL_OVERVIEW.ADS.OPEN')"
    data-overview-block="ads"
  >
    <OverviewStats :items="tiles" :days="days" />
    <p
      v-if="ads.connected && otherCurrencies.length"
      class="m-0 text-xs break-words text-n-slate-11"
      data-overview-currencies
    >
      {{
        t('SOCIAL_OVERVIEW.ADS.CURRENCIES', {
          currency: ads.currency,
          others: otherCurrencies.join(', '),
        })
      }}
    </p>
    <!-- A card left alone on its row takes the whole row. -->
    <div
      v-if="spendChart || conversationsChart"
      class="grid min-w-0 gap-3 lg:grid-cols-2 lg:[&>*:last-child:nth-child(odd)]:col-span-2"
    >
      <OverviewChart
        v-if="spendChart"
        :title="spendChart.title"
        :note="spendChart.note"
        :chart="spendChart.chart"
        :format="money"
        :short-format="shortNumber"
        data-overview-chart="spend"
      />
      <OverviewChart
        v-if="conversationsChart"
        :title="conversationsChart.title"
        :note="conversationsChart.note"
        :chart="conversationsChart.chart"
        data-overview-chart="ad-conversations"
      />
    </div>
  </OverviewBlock>
</template>
