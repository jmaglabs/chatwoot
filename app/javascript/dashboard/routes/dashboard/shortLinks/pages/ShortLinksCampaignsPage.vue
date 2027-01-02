<script setup>
// "Campanhas": the links grouped by the campaign typed in each one.
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useAccount } from 'dashboard/composables/useAccount';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import { EXACT_TEXT } from 'dashboard/helper/shortLinks';

import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import { SHORT_LINK_ROUTES } from '../shortLinks.routes';

const { t } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();
const { formatFullNumber } = useNumberFormatter();
const { run, isPending } = useAbortableRequest();

const campaigns = ref(null);
const loadError = ref('');

const load = async () => {
  loadError.value = '';
  try {
    const response = await run(signal => ShortLinksAPI.campaigns({ signal }));
    if (response) campaigns.value = response.data.payload;
  } catch {
    loadError.value = t('SHORT_LINKS.CAMPAIGNS.LOAD_ERROR');
  }
};

watch(
  () => [route.name, route.params.accountId],
  ([name]) => {
    if (name === SHORT_LINK_ROUTES.CAMPAIGNS) load();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SHORT_LINKS.CAMPAIGNS.TITLE')"
    :description="t('SHORT_LINKS.CAMPAIGNS.DESCRIPTION')"
    :class="EXACT_TEXT"
    stable-scrollbar
  >
    <ListingState
      v-if="!campaigns || loadError"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <CrmEmptyState
      v-else-if="!campaigns.length"
      icon="i-lucide-megaphone"
      :title="t('SHORT_LINKS.CAMPAIGNS.EMPTY.TITLE')"
      :hint="t('SHORT_LINKS.CAMPAIGNS.EMPTY.HINT')"
    />
    <ul
      v-else
      class="flex flex-col p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      :class="{ 'opacity-60': isPending }"
      :aria-busy="isPending"
    >
      <li
        v-for="campaign in campaigns"
        :key="campaign.name"
        class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-center"
        data-testid="short-link-campaign-row"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <span
            class="text-sm font-medium text-n-slate-12 [overflow-wrap:anywhere]"
          >
            {{ campaign.name }}
          </span>
          <dl class="flex flex-wrap m-0 text-xs gap-x-4 gap-y-1">
            <div class="flex gap-1">
              <dt class="text-n-slate-11">
                {{ t('SHORT_LINKS.CAMPAIGNS.LINKS') }}
              </dt>
              <dd class="m-0 font-medium tabular-nums text-n-slate-12">
                {{ formatFullNumber(campaign.links_count) }}
              </dd>
            </div>
            <div class="flex gap-1">
              <dt class="text-n-slate-11">
                {{ t('SHORT_LINKS.CAMPAIGNS.CLICKS') }}
              </dt>
              <dd class="m-0 font-medium tabular-nums text-n-slate-12">
                {{ formatFullNumber(campaign.clicks_count) }}
              </dd>
            </div>
            <div class="flex gap-1">
              <dt class="text-n-slate-11">
                {{ t('SHORT_LINKS.CAMPAIGNS.LAST_CLICK') }}
              </dt>
              <dd class="m-0 text-n-slate-12">
                <LastActivity
                  v-if="campaign.last_clicked_at"
                  :time="campaign.last_clicked_at"
                />
                <template v-else>
                  {{ t('SHORT_LINKS.CAMPAIGNS.NEVER') }}
                </template>
              </dd>
            </div>
          </dl>
        </div>
        <div class="flex flex-wrap items-center gap-x-4 gap-y-1 shrink-0">
          <RouterLink
            :to="
              accountScopedRoute(
                SHORT_LINK_ROUTES.LIST,
                {},
                { campaign: campaign.name }
              )
            "
            class="text-sm text-n-blue-11 hover:underline"
            :aria-label="
              t('SHORT_LINKS.CAMPAIGNS.SEE_LINKS_OF', { name: campaign.name })
            "
            data-testid="short-link-campaign-links"
          >
            {{ t('SHORT_LINKS.CAMPAIGNS.SEE_LINKS') }}
          </RouterLink>
          <RouterLink
            :to="
              accountScopedRoute(
                SHORT_LINK_ROUTES.REPORT,
                {},
                { campaign: campaign.name }
              )
            "
            class="text-sm text-n-blue-11 hover:underline"
            :aria-label="
              t('SHORT_LINKS.CAMPAIGNS.SEE_REPORT_OF', { name: campaign.name })
            "
            data-testid="short-link-campaign-report"
          >
            {{ t('SHORT_LINKS.CAMPAIGNS.SEE_REPORT') }}
          </RouterLink>
        </div>
      </li>
    </ul>
  </CrmPageLayout>
</template>
