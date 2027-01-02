<script setup>
// The overview of the Social media system, on its home: what waits for the
// person right now, the numbers of a period and the profiles behind them.
// The API (Social::Overview) already cut every part by what the person may
// open, and a part that is not there is not drawn. The shortcuts to the
// areas of the system come in the slot, and stay while the numbers load or
// fail.
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialOverviewAPI from 'dashboard/api/socialOverview';
import Button from 'dashboard/components-next/button/Button.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import {
  DEFAULT_PERIOD,
  PERIODS,
  dayOf,
  needsYouOf,
  periodOf,
} from './overview';
import OverviewAds from './OverviewAds.vue';
import OverviewAutomations from './OverviewAutomations.vue';
import OverviewConnections from './OverviewConnections.vue';
import OverviewGoogle from './OverviewGoogle.vue';
import OverviewNeedsYou from './OverviewNeedsYou.vue';
import OverviewNextSteps from './OverviewNextSteps.vue';
import OverviewPublications from './OverviewPublications.vue';
import OverviewSkeleton from './OverviewSkeleton.vue';
import OverviewSocial from './OverviewSocial.vue';
import OverviewUpcoming from './OverviewUpcoming.vue';

const route = useRoute();
const router = useRouter();
const { t, locale } = useI18n();
const { accountId } = useAccount();
const { run, isPending } = useAbortableRequest();

const overview = ref(null);
const failed = ref(false);

// The period lives in the address, so that it survives a reload and a link.
const days = computed(() => periodOf(route.query.days));
const PERIOD_LABELS = {
  7: () => t('REPORT_SECTIONS.PERIODS.DAYS_7'),
  30: () => t('REPORT_SECTIONS.PERIODS.DAYS_30'),
  90: () => t('REPORT_SECTIONS.PERIODS.DAYS_90'),
};
const periods = computed(() =>
  PERIODS.map(key => ({ key, label: PERIOD_LABELS[key]() }))
);
const pick = value => {
  if (value === days.value) return;
  router.replace({
    query: {
      ...route.query,
      days: value === DEFAULT_PERIOD ? undefined : value,
    },
  });
};

const load = async () => {
  failed.value = false;
  try {
    const response = await run(signal =>
      SocialOverviewAPI.get({ days: days.value, signal })
    );
    if (response) overview.value = response.data;
  } catch (error) {
    // The numbers of another period must not stay under the one just asked.
    overview.value = null;
    failed.value = true;
  }
};

watch(
  [accountId, days],
  ([account], [before] = []) => {
    if (account !== before) overview.value = null;
    load();
  },
  { immediate: true }
);

const isLoading = computed(() => !overview.value && !failed.value);

const connections = computed(() => overview.value?.connections || []);
const missing = computed(() => overview.value?.missing || []);
const inboxes = computed(() =>
  connections.value.filter(item => item.kind === 'inbox')
);
// { inbox id => { name, network } }: the comments that wait, by profile.
const profiles = computed(() =>
  Object.fromEntries(
    inboxes.value.map(({ id, name, network }) => [id, { name, network }])
  )
);
// A review only tells its profile when there is more than one.
const hasManyGoogleProfiles = computed(
  () => connections.value.filter(item => item.kind === 'google').length > 1
);

const needsYou = computed(() => needsYouOf(overview.value));
const upcoming = computed(() =>
  overview.value?.publications?.next?.length
    ? overview.value.publications
    : null
);

// What is drawn, first what has numbers today: the profiles and their
// comments, the reviews and the ads. Automations that do not exist yet and
// posts never made here become a next step, not a block of zeros.
const shown = computed(() => {
  const { comments, posts, reviews, ads, automations, publications } =
    overview.value || {};
  return {
    social: Boolean(comments || posts),
    google: Boolean(reviews),
    ads: Boolean(ads),
    automations: Boolean(automations?.total),
    made: Boolean(
      publications && (publications.any || publications.story_rules.total)
    ),
  };
});
const hasPeriod = computed(() => Object.values(shown.value).some(Boolean));
// Nothing connected for this person: the page says so once, instead of
// every part saying it.
const hasAnything = computed(() => {
  const { comments, posts, reviews, ads, automations, publications } =
    overview.value || {};
  return (
    connections.value.length > 0 ||
    [comments, posts, reviews, ads, automations, publications].some(Boolean)
  );
});

const period = computed(() => overview.value?.period);
const rangeText = computed(() => {
  if (!period.value) return '';
  const { from, to, days: length } = period.value;
  return t('SOCIAL_OVERVIEW.PERIOD.RANGE', {
    from: formatReportDate(dayOf(from), locale.value),
    to: formatReportDate(dayOf(to), locale.value),
    days: length,
  });
});

const connectionsSection = ref(null);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-8" data-social-overview>
    <OverviewSkeleton v-if="isLoading" part="now" />
    <div
      v-else-if="failed"
      role="alert"
      class="flex flex-wrap items-center justify-between min-w-0 p-4 gap-x-4 gap-y-3 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      data-overview-error
    >
      <p class="flex items-start flex-1 min-w-0 gap-2 m-0 text-sm basis-48">
        <span
          class="flex-shrink-0 mt-0.5 i-lucide-triangle-alert size-4 text-n-ruby-11"
        />
        <span class="min-w-0 break-words text-n-slate-12">
          {{ t('SOCIAL_OVERVIEW.ERROR.TEXT') }}
        </span>
      </p>
      <Button
        :label="t('SOCIAL_OVERVIEW.ERROR.RETRY')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        data-overview-retry
        @click="load"
      />
    </div>
    <OverviewConnections
      v-else-if="!hasAnything"
      :connections="[]"
      :missing="missing"
    />
    <section v-else class="flex flex-col min-w-0 gap-3" data-overview-now>
      <h2
        class="m-0 text-xs font-medium tracking-wide uppercase text-n-slate-10"
      >
        {{ t('SOCIAL_OVERVIEW.NOW.TITLE') }}
      </h2>
      <OverviewNeedsYou
        :items="needsYou"
        :profiles="profiles"
        @show-connections="connectionsSection?.show()"
      />
      <OverviewUpcoming
        v-if="upcoming"
        :publications="upcoming"
        :time-zone="period.time_zone"
      />
    </section>

    <slot />

    <OverviewSkeleton v-if="isLoading" part="period" />
    <template v-else-if="overview && hasAnything">
      <section
        v-if="hasPeriod"
        class="flex flex-col min-w-0 gap-6"
        data-overview-period
      >
        <header
          class="flex flex-wrap items-end justify-between min-w-0 gap-x-4 gap-y-3"
        >
          <div class="flex flex-col flex-1 min-w-0 gap-1 basis-56">
            <h2
              class="m-0 text-xs font-medium tracking-wide uppercase text-n-slate-10"
            >
              {{ t('SOCIAL_OVERVIEW.PERIOD.TITLE') }}
            </h2>
            <p
              class="m-0 text-sm break-words text-n-slate-11"
              data-overview-range
            >
              {{ rangeText }}
            </p>
          </div>
          <div
            role="group"
            :aria-label="t('SOCIAL_OVERVIEW.PERIOD.PICK')"
            class="max-w-full"
            data-overview-periods
          >
            <TabBar
              class="max-w-full"
              :tabs="periods"
              :initial-active-tab="PERIODS.indexOf(days)"
              @tab-changed="pick($event.key)"
            />
          </div>
        </header>
        <div
          class="flex flex-col min-w-0 gap-8 transition-opacity"
          :class="{ 'opacity-60': isPending }"
          :aria-busy="isPending"
        >
          <OverviewSocial
            v-if="shown.social"
            :comments="overview.comments"
            :posts="overview.posts"
            :days="period.days"
            :time-zone="period.time_zone"
          />
          <OverviewGoogle
            v-if="shown.google"
            :reviews="overview.reviews"
            :days="period.days"
            :time-zone="period.time_zone"
            :show-profile="hasManyGoogleProfiles"
          />
          <OverviewAds
            v-if="shown.ads"
            :ads="overview.ads"
            :days="period.days"
          />
          <OverviewAutomations
            v-if="shown.automations"
            :automations="overview.automations"
            :days="period.days"
          />
          <OverviewPublications
            v-if="shown.made"
            :publications="overview.publications"
            :days="period.days"
          />
        </div>
      </section>
      <OverviewNextSteps
        :publications="overview.publications"
        :automations="overview.automations"
        :has-inboxes="inboxes.length > 0"
      />
      <OverviewConnections
        ref="connectionsSection"
        :connections="connections"
        :missing="missing"
        @reconnected="load"
      />
    </template>
  </div>
</template>
