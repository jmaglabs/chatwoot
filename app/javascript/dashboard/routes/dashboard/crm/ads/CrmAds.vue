<script setup>
// CRM › Anúncios: spend and return per campaign, and the list of ads with what
// each one brought. Without an ad account only the list shows, with a notice
// that says what is missing and reconnects the Instagram login right there.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import InstagramAdsLogin from '../../settings/metaCapi/components/InstagramAdsLogin.vue';
import AdsList from './AdsList.vue';
import AdsReport from './AdsReport.vue';

const { t } = useI18n();
const { accountId, accountScopedRoute } = useAccount();

const view = ref('report');
const hasAdAccounts = ref(true);
const metaAds = ref(null);

const views = computed(() => [
  { key: 'report', label: t('CRM_ADS.VIEWS.REPORT') },
  { key: 'list', label: t('CRM_ADS.VIEWS.LIST') },
]);

// The Instagram login of the account that still cannot read the ads.
const blockedLogin = computed(() => {
  const login = metaAds.value?.login;
  return login && login.status !== 'ok' ? login : null;
});

const showMetaAds = data => {
  metaAds.value = data.ads;
  if (data.ads?.accounts?.length) {
    view.value = 'report';
    hasAdAccounts.value = true;
  }
};

// A login that already reads the ads brings its ad accounts when checked. The
// notice with the links stays when the settings cannot be loaded.
const loadMetaAds = async () => {
  const forAccount = accountId.value;
  const isCurrent = () => forAccount === accountId.value;
  try {
    const { data } = await MetaCapiAPI.getSettings();
    if (!isCurrent()) return;
    metaAds.value = data.ads;
    if (data.ads?.login?.status !== 'ok') return;
    const { data: checked } = await MetaCapiAPI.checkToken();
    if (isCurrent()) showMetaAds(checked);
  } catch {
    if (isCurrent()) metaAds.value = null;
  }
};

const onNoAdAccounts = () => {
  hasAdAccounts.value = false;
  loadMetaAds();
};

watch(accountId, () => {
  view.value = 'report';
  hasAdAccounts.value = true;
  metaAds.value = null;
});
</script>

<template>
  <AdsReport
    v-if="hasAdAccounts && view === 'report'"
    :key="accountId"
    @no-ad-accounts="onNoAdAccounts"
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
    <template v-else #notice>
      <div
        class="flex flex-col items-start gap-1 p-3 text-sm rounded-xl bg-n-blue-2 text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-blue-4"
        data-testid="ads-connect"
      >
        <p class="mb-0 break-words">
          {{
            t(
              blockedLogin
                ? 'CRM_ADS.REPORT.CONNECT_LOGIN'
                : 'CRM_ADS.REPORT.CONNECT'
            )
          }}
        </p>
        <InstagramAdsLogin
          v-if="blockedLogin"
          class="w-full my-2"
          :login="blockedLogin"
          :permission="metaAds.required_permission"
          @checked="showMetaAds"
        />
        <RouterLink
          :to="accountScopedRoute('meta_capi_settings')"
          class="font-medium text-n-blue-11 hover:underline"
        >
          {{ t('CRM_ADS.REPORT.CONNECT_LINK') }}
        </RouterLink>
        <RouterLink
          :to="accountScopedRoute('google_ads_settings')"
          class="font-medium text-n-blue-11 hover:underline"
        >
          {{ t('CRM_ADS.REPORT.CONNECT_GOOGLE_LINK') }}
        </RouterLink>
      </div>
    </template>
  </AdsList>
</template>
