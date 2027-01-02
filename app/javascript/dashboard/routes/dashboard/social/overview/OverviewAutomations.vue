<script setup>
// What the automations of the comments did in the period and which ones ran
// the most. Only for an account that has some: without any, the page invites
// to the first one instead.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { formatCount } from '../../crm/ads/helpers';
import { tileOf } from './overview';
import OverviewBarList from './OverviewBarList.vue';
import OverviewBlock from './OverviewBlock.vue';
import OverviewCard from './OverviewCard.vue';
import OverviewStats from './OverviewStats.vue';

const props = defineProps({
  automations: { type: Object, required: true }, // the block of the API
  days: { type: Number, required: true },
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const count = value => formatCount(value, locale.value);

// Nothing ran, now or before: one line says it, in place of zeros.
const isQuiet = computed(() => {
  const { runs } = props.automations;
  return !runs?.value && !runs?.previous;
});

// More or fewer comments taken is how the audience moved, not a result: only
// the conversations opened and the failures take a side.
const tiles = computed(() => {
  const { automations } = props;
  return [
    tileOf(
      'RUNS',
      t('SOCIAL_OVERVIEW.AUTOMATIONS.STATS.RUNS'),
      automations.runs,
      count,
      { neutral: true }
    ),
    tileOf(
      'DIRECTS',
      t('SOCIAL_OVERVIEW.AUTOMATIONS.STATS.DIRECTS'),
      automations.directs,
      count,
      { neutral: true }
    ),
    tileOf(
      'PUBLIC_REPLIES',
      t('SOCIAL_OVERVIEW.AUTOMATIONS.STATS.PUBLIC_REPLIES'),
      automations.public_replies,
      count,
      { neutral: true }
    ),
    tileOf(
      'CONVERSATIONS',
      t('SOCIAL_OVERVIEW.AUTOMATIONS.STATS.CONVERSATIONS'),
      automations.conversations,
      count
    ),
    tileOf(
      'FAILED',
      t('SOCIAL_OVERVIEW.AUTOMATIONS.STATS.FAILED'),
      automations.failed,
      count,
      { lowerIsBetter: true }
    ),
  ];
});

// Each one opens what it did, comment by comment.
const top = computed(() =>
  (props.automations.top || []).map(item => ({
    key: String(item.id),
    label: item.name || '',
    value: item.runs,
    text: count(item.runs),
    to: wayTo(
      'instagram_comment_automations_history',
      {},
      { automationId: item.id }
    ),
  }))
);
</script>

<template>
  <OverviewBlock
    :title="t('SOCIAL_OVERVIEW.AUTOMATIONS.TITLE')"
    icon="i-lucide-zap"
    :hint="
      t('SOCIAL_OVERVIEW.AUTOMATIONS.ACTIVE', {
        active: count(automations.active),
        total: count(automations.total),
      })
    "
    :to="wayTo('instagram_comment_automations')"
    :link-label="t('SOCIAL_OVERVIEW.AUTOMATIONS.OPEN')"
    data-overview-block="automations"
  >
    <p
      v-if="isQuiet"
      class="m-0 text-sm break-words text-n-slate-11"
      data-overview-empty
    >
      {{ t('SOCIAL_OVERVIEW.AUTOMATIONS.EMPTY') }}
    </p>
    <template v-else>
      <OverviewStats :items="tiles" :days="days" />
      <OverviewCard
        v-if="top.length"
        :title="t('SOCIAL_OVERVIEW.AUTOMATIONS.TOP.TITLE')"
        data-overview-top-automations
      >
        <OverviewBarList :items="top" tone="iris" />
      </OverviewCard>
    </template>
  </OverviewBlock>
</template>
