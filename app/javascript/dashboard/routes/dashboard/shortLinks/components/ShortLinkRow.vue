<script setup>
// One short link in the list: what it is, where it takes, how it is doing.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import { linkLabel, plainAddress } from 'dashboard/helper/shortLinks';

import Button from 'dashboard/components-next/button/Button.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import { SHORT_LINK_ROUTES } from '../shortLinks.routes';

const props = defineProps({
  link: { type: Object, required: true },
  isBusy: { type: Boolean, default: false },
});

const emit = defineEmits(['copy', 'share', 'edit', 'turn', 'delete']);

const STATE_STYLES = {
  on: 'bg-n-teal-3 text-n-teal-11',
  off: 'bg-n-slate-3 text-n-slate-11',
  expired: 'bg-n-amber-3 text-n-amber-11',
  limit_reached: 'bg-n-amber-3 text-n-amber-11',
};

const { t, locale } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { formatFullNumber } = useNumberFormatter();

const address = computed(() => plainAddress(props.link.short_url));
const stateLabel = computed(
  () =>
    ({
      on: t('SHORT_LINKS.STATES.ON'),
      off: t('SHORT_LINKS.STATES.OFF'),
      expired: t('SHORT_LINKS.STATES.EXPIRED'),
      limit_reached: t('SHORT_LINKS.STATES.LIMIT_REACHED'),
    })[props.link.state]
);
// With a limit of clicks, how far the link is from it.
const clicks = computed(() => {
  const { clicks_count: count, max_clicks: max } = props.link;
  if (!max) {
    return t('SHORT_LINKS.CLICKS', { count: formatFullNumber(count) }, count);
  }
  return t(
    'SHORT_LINKS.CLICKS_OF',
    { count: formatFullNumber(count), max: formatFullNumber(max) },
    max
  );
});
const expiry = computed(() => {
  if (!props.link.expires_at) return '';
  const date = formatReportDate(
    new Date(props.link.expires_at * 1000),
    locale.value,
    'shortDateTime'
  );
  return props.link.state === 'expired'
    ? t('SHORT_LINKS.LIST.EXPIRED', { date })
    : t('SHORT_LINKS.LIST.EXPIRES', { date });
});
const campaignRoute = computed(() =>
  accountScopedRoute(
    SHORT_LINK_ROUTES.LIST,
    {},
    { campaign: props.link.utm_campaign }
  )
);
const reportRoute = computed(() =>
  accountScopedRoute(
    SHORT_LINK_ROUTES.REPORT,
    {},
    { short_link_id: props.link.id }
  )
);

const menu = computed(() => [
  {
    key: 'clicks',
    label: t('SHORT_LINKS.LIST.ACTIONS.CLICKS'),
    icon: 'i-lucide-chart-column',
  },
  {
    key: 'edit',
    label: t('SHORT_LINKS.LIST.ACTIONS.EDIT'),
    icon: 'i-lucide-pencil',
  },
  props.link.active
    ? {
        key: 'off',
        label: t('SHORT_LINKS.LIST.ACTIONS.TURN_OFF'),
        icon: 'i-lucide-power',
      }
    : {
        key: 'on',
        label: t('SHORT_LINKS.LIST.ACTIONS.TURN_ON'),
        icon: 'i-lucide-power',
      },
  {
    key: 'delete',
    label: t('SHORT_LINKS.LIST.ACTIONS.DELETE'),
    icon: 'i-lucide-trash-2',
    isDanger: true,
  },
]);

const choose = key => {
  if (key === 'clicks') router.push(reportRoute.value);
  else if (key === 'edit') emit('edit');
  else if (key === 'delete') emit('delete');
  else emit('turn', key === 'on');
};
</script>

<template>
  <li
    class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-start"
    data-testid="short-link"
    :data-state="link.state"
  >
    <div class="flex flex-col flex-1 min-w-0 gap-1">
      <div class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1">
        <span
          class="min-w-0 text-sm font-medium text-n-slate-12 [overflow-wrap:anywhere]"
          data-testid="short-link-label"
        >
          {{ link.title || address }}
        </span>
        <span
          class="px-2 py-0.5 text-xs font-medium rounded-full shrink-0"
          :class="STATE_STYLES[link.state]"
          data-testid="short-link-state"
        >
          {{ stateLabel }}
        </span>
      </div>
      <span
        v-if="link.title"
        class="text-sm text-n-slate-12 [overflow-wrap:anywhere]"
        data-testid="short-link-url"
      >
        {{ address }}
      </span>
      <span
        class="text-xs text-n-slate-11 line-clamp-2 [overflow-wrap:anywhere]"
        :title="link.destination_url"
      >
        {{ t('SHORT_LINKS.LIST.OPENS') }}
        <a
          :href="link.destination_url"
          target="_blank"
          rel="noopener noreferrer nofollow"
          class="text-n-slate-11 hover:underline hover:text-n-slate-12"
          data-testid="short-link-destination"
        >
          {{ link.destination_url }}
        </a>
      </span>
      <span
        class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
      >
        <RouterLink
          :to="reportRoute"
          class="font-medium hover:underline"
          :class="
            link.state === 'limit_reached'
              ? 'text-n-amber-11'
              : 'text-n-slate-12'
          "
          data-testid="short-link-clicks"
        >
          {{ clicks }}
        </RouterLink>
        <span v-if="link.last_clicked_at">
          {{ t('SHORT_LINKS.LIST.LAST_CLICK') }}
          <LastActivity :time="link.last_clicked_at" />
        </span>
        <span
          v-if="expiry"
          :class="{ 'text-n-amber-11': link.state === 'expired' }"
          data-testid="short-link-expiry"
        >
          {{ expiry }}
        </span>
        <RouterLink
          v-if="link.utm_campaign"
          :to="campaignRoute"
          class="text-n-slate-11 hover:underline hover:text-n-slate-12 [overflow-wrap:anywhere]"
          :aria-label="
            t('SHORT_LINKS.LIST.CAMPAIGN_LINKS', { name: link.utm_campaign })
          "
          data-testid="short-link-campaign"
        >
          {{ t('SHORT_LINKS.LIST.CAMPAIGN', { name: link.utm_campaign }) }}
        </RouterLink>
      </span>
    </div>
    <div class="flex items-center gap-2 shrink-0">
      <Button
        type="button"
        variant="faded"
        color="slate"
        size="sm"
        icon="i-lucide-copy"
        :label="t('SHORT_LINKS.LIST.ACTIONS.COPY')"
        :aria-label="t('SHORT_LINKS.LIST.ACTIONS.COPY_LINK', { url: address })"
        data-testid="short-link-copy"
        @click="emit('copy')"
      />
      <Button
        type="button"
        variant="faded"
        color="slate"
        size="sm"
        icon="i-lucide-qr-code"
        :label="t('SHORT_LINKS.LIST.ACTIONS.QR')"
        data-testid="short-link-share-open"
        @click="emit('share')"
      />
      <RowMenu
        :items="menu"
        :label="t('LISTING.ROW_MENU', { name: linkLabel(link) })"
        :disabled="isBusy"
        @select="choose"
      />
    </div>
  </li>
</template>
