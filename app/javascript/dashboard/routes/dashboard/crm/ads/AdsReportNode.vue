<script setup>
// One line of the ads report: a campaign that opens to its ad sets, an ad set
// that opens to its ads, or an ad.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { formatCount, formatMoney, formatReturn } from './helpers';

const props = defineProps({
  node: { type: Object, required: true },
  currency: { type: String, required: true },
  level: {
    type: String,
    default: 'campaign',
    validator: value => ['campaign', 'adset', 'ad'].includes(value),
  },
  platform: { type: String, default: 'meta' },
  // On campaigns, when the report has more than one platform.
  showsPlatform: { type: Boolean, default: false },
  startsOpen: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const children = computed(() => props.node.adsets || props.node.ads || []);
const childLevel = computed(() => (props.node.adsets ? 'adset' : 'ad'));
// The only ad set of a campaign opens with it, straight to the ads.
const open = ref(props.startsOpen);

const levelLabel = computed(
  () =>
    ({
      campaign: props.showsPlatform
        ? `${t('CRM_ADS.REPORT.CAMPAIGN')} · ${t(`CRM_ADS.REPORT.PLATFORM_NAMES.${props.platform}`)}`
        : t('CRM_ADS.REPORT.CAMPAIGN'),
      adset:
        props.platform === 'google'
          ? t('CRM_ADS.REPORT.ADSET_GOOGLE')
          : t('CRM_ADS.REPORT.ADSET'),
      ad: t('CRM_ADS.REPORT.AD'),
    })[props.level]
);

const empty = computed(() => t('CRM_ADS.REPORT.EMPTY_VALUE'));
const count = value => formatCount(value, locale.value);
const money = value =>
  value === null
    ? empty.value
    : formatMoney(value, props.currency, locale.value);

// Two rows on a wide screen: each cost falls under what it pays for.
const metrics = computed(() => [
  ['spend', t('CRM_ADS.REPORT.SPEND'), money(props.node.spend)],
  [
    'conversations',
    t('CRM_ADS.REPORT.CONVERSATIONS'),
    count(props.node.conversations),
  ],
  ['leads', t('CRM_ADS.REPORT.LEADS'), count(props.node.leads)],
  ['sales', t('CRM_ADS.REPORT.SALES'), count(props.node.sales)],
  ['revenue', t('CRM_ADS.REPORT.REVENUE'), money(props.node.revenue)],
  [
    'return',
    t('CRM_ADS.REPORT.RETURN'),
    props.node.return === null
      ? empty.value
      : formatReturn(props.node.return, locale.value),
  ],
  [
    'cost_per_conversation',
    t('CRM_ADS.REPORT.COST_PER_CONVERSATION'),
    money(props.node.cost_per_conversation),
  ],
  [
    'cost_per_lead',
    t('CRM_ADS.REPORT.COST_PER_LEAD'),
    money(props.node.cost_per_lead),
  ],
  [
    'cost_per_sale',
    t('CRM_ADS.REPORT.COST_PER_SALE'),
    money(props.node.cost_per_sale),
  ],
]);
</script>

<template>
  <div
    class="flex flex-col min-w-0 gap-3"
    :class="
      level === 'campaign'
        ? 'p-3 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container'
        : 'pt-3 border-t border-n-weak'
    "
    :data-testid="`ads-${level}`"
  >
    <div class="flex items-start justify-between min-w-0 gap-2">
      <component
        :is="children.length ? 'button' : 'div'"
        :type="children.length ? 'button' : undefined"
        :aria-expanded="children.length ? open : undefined"
        class="flex items-start min-w-0 gap-2 p-0 text-start"
        :class="{ 'w-full': children.length }"
        @click="open = children.length > 0 && !open"
      >
        <span
          v-if="children.length"
          class="flex-shrink-0 mt-0.5 transition-transform i-lucide-chevron-right size-4 text-n-slate-11 rtl:rotate-180"
          :class="{ 'rotate-90 rtl:rotate-90': open }"
        />
        <span class="flex flex-col min-w-0">
          <span class="text-xs text-n-slate-11">{{ levelLabel }}</span>
          <span
            class="text-sm font-medium text-n-slate-12 [overflow-wrap:anywhere]"
          >
            {{ node.name || t('CRM_ADS.REPORT.NO_NAME') }}
          </span>
        </span>
      </component>
      <RouterLink
        v-if="node.crm_ad_id"
        :to="accountScopedRoute('crm_ad', { adId: node.crm_ad_id })"
        :aria-label="t('CRM_ADS.REPORT.OPEN_AD')"
        :title="t('CRM_ADS.REPORT.OPEN_AD')"
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-8 text-n-blue-11 hover:bg-n-alpha-2"
      >
        <span class="i-lucide-message-circle size-4" />
      </RouterLink>
    </div>
    <dl
      class="grid grid-cols-2 gap-x-3 gap-y-2 m-0 sm:grid-cols-3 lg:grid-cols-5"
    >
      <div
        v-for="[key, label, value] in metrics"
        :key="key"
        class="flex flex-col min-w-0"
        :data-testid="`metric-${key}`"
      >
        <dt class="text-xs break-words text-n-slate-11">{{ label }}</dt>
        <dd
          class="m-0 text-sm font-medium break-words tabular-nums text-n-slate-12"
        >
          {{ value }}
        </dd>
      </div>
    </dl>
    <div v-if="open" class="flex flex-col min-w-0 gap-3 sm:ps-4">
      <AdsReportNode
        v-for="child in children"
        :key="child.id"
        :node="child"
        :level="childLevel"
        :platform="platform"
        :currency="currency"
        :starts-open="childLevel === 'adset' && children.length === 1"
      />
    </div>
  </div>
</template>
