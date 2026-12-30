<script setup>
// CRM › Anúncios: spend and return per campaign, and the list of ads with what
// each one brought. Without an ad account only the list shows: what is missing
// is said in Conexões, in the Instagram connection.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import AdsList from './AdsList.vue';
import AdsReport from './AdsReport.vue';

const { t } = useI18n();
const { accountId } = useAccount();

const view = ref('report');
const hasAdAccounts = ref(true);

const views = computed(() => [
  { key: 'report', label: t('CRM_ADS.VIEWS.REPORT') },
  { key: 'list', label: t('CRM_ADS.VIEWS.LIST') },
]);

watch(accountId, () => {
  view.value = 'report';
  hasAdAccounts.value = true;
});
</script>

<template>
  <AdsReport
    v-if="hasAdAccounts && view === 'report'"
    :key="accountId"
    @no-ad-accounts="hasAdAccounts = false"
  >
    <template #views>
      <TabBar
        :tabs="views"
        :initial-active-tab="0"
        data-testid="ads-views"
        @tab-changed="view = $event.key"
      />
    </template>
  </AdsReport>
  <AdsList v-else>
    <template v-if="hasAdAccounts" #views>
      <TabBar
        :tabs="views"
        :initial-active-tab="1"
        data-testid="ads-views"
        @tab-changed="view = $event.key"
      />
    </template>
  </AdsList>
</template>
