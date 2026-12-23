<script setup>
// Configurações > Google Ads: the ad accounts of the ads report and the
// tracked links of the ads. The login with Google is connected and
// disconnected in Integrações > Anúncios > Google Ads; this page only says
// whether it is there.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import { useAccount } from 'dashboard/composables/useAccount';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import AdAccounts from '../metaCapi/components/AdAccounts.vue';
import AdLinks from './components/AdLinks.vue';
import SettingsLayout from '../SettingsLayout.vue';
import CredentialStatusList from '../integrations/CredentialStatusList.vue';
import { CREDENTIAL_ROUTE, adsCredentials } from '../integrations/credentials';

const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);

const loginCredential = computed(() =>
  adsCredentials({ google: settings.value })
);

const formatDate = value =>
  value
    ? new Intl.DateTimeFormat(String(locale.value || 'en').replace('_', '-'), {
        dateStyle: 'short',
        timeStyle: 'short',
      }).format(new Date(value))
    : '';

async function loadSettings() {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await GoogleAdsAPI.getSettings();
    settings.value = data;
  } catch {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
}

onMounted(() => {
  // Google still comes back here (GoogleAds::CallbacksController): the result
  // belongs to the login, in Integrações.
  if (route.query.result) {
    router.replace(
      accountScopedRoute(
        CREDENTIAL_ROUTE,
        { group: 'ads', service: 'google_ads' },
        { result: route.query.result }
      )
    );
    return;
  }
  loadSettings();
});
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('GOOGLE_ADS.TITLE')"
        :description="t('GOOGLE_ADS.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex flex-col max-w-3xl gap-6 pb-10">
        <div
          v-if="isLoading"
          class="flex items-center gap-2 text-n-slate-11 text-body-main"
        >
          <Spinner />
          {{ t('GOOGLE_ADS.LOADING') }}
        </div>

        <div
          v-else-if="loadFailed"
          role="alert"
          class="flex items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 text-body-main"
        >
          <span>{{ t('GOOGLE_ADS.LOAD_ERROR') }}</span>
          <NextButton
            data-testid="google-retry"
            :label="t('GOOGLE_ADS.RETRY')"
            slate
            faded
            sm
            @click="loadSettings"
          />
        </div>

        <template v-else>
          <!-- Login: only the status; it is connected in Integrações -->
          <section
            class="flex flex-col min-w-0 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
            data-testid="google-login"
          >
            <div class="flex flex-col min-w-0 gap-1 px-4 pt-4">
              <h3 class="mb-0 break-words text-heading-2 text-n-slate-12">
                {{ t('GOOGLE_ADS.LOGIN.TITLE') }}
              </h3>
              <p class="mb-0 break-words text-body-main text-n-slate-11">
                {{ t('GOOGLE_ADS.LOGIN.MOVED') }}
              </p>
            </div>
            <CredentialStatusList :data="loginCredential" group="ads" />
          </section>

          <AdAccounts
            platform="google"
            :ads="settings.ads"
            :token-configured="settings.connected"
            :token-status="settings.token_status"
            :format-date="formatDate"
            @saved="settings = $event"
          />
        </template>

        <AdLinks />
      </div>
    </template>
  </SettingsLayout>
</template>
