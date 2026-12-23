<script setup>
import { computed, onDeactivated, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// Integrações > Google Ads: the login with Google that reads what the ads
// cost. Connect, connect again and disconnect, as the Google Ads page had.
// Google comes back with ?result= (the Google Ads page forwards it here).
const RESULTS = ['connected', 'denied', 'incomplete', 'failed', 'not_allowed'];

const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);
const busy = ref('');
const error = ref('');
const disconnectDialog = ref(null);

// How the visit to Google ended (GoogleAds::CallbacksController).
const result = ref(
  RESULTS.includes(route.query.result) ? route.query.result : ''
);

const isRefused = computed(() => settings.value?.token_status === 'invalid');
// What Google said, when it adds something to the text of the screen.
const refusalDetail = computed(() => {
  const detail = settings.value?.token_error;
  return isRefused.value && detail !== t('GOOGLE_ADS.LOGIN.REFUSED')
    ? detail
    : '';
});

const formatDate = value =>
  value
    ? new Intl.DateTimeFormat(String(locale.value || 'en').replace('_', '-'), {
        dateStyle: 'short',
        timeStyle: 'short',
      }).format(new Date(value))
    : '';

const connectedText = computed(() => {
  const date = formatDate(settings.value.connected_at);
  const name = settings.value.connected_by;
  return name
    ? t('GOOGLE_ADS.LOGIN.CONNECTED_BY', { date, name })
    : t('GOOGLE_ADS.LOGIN.CONNECTED_AT', { date });
});

async function load() {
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

async function request(key, action) {
  if (busy.value) return;
  busy.value = key;
  error.value = '';
  try {
    await action();
  } catch (e) {
    error.value = e?.response?.data?.message || t('GOOGLE_ADS.SAVE_ERROR');
  } finally {
    busy.value = '';
  }
}

const connect = () =>
  request('connect', async () => {
    const { data } = await GoogleAdsAPI.authorize();
    window.location.assign(data.url);
  });

const disconnect = () =>
  request('disconnect', async () => {
    const { data } = await GoogleAdsAPI.disconnect();
    settings.value = data;
    result.value = '';
    useAlert(t('GOOGLE_ADS.LOGIN.DISCONNECTED'));
  }).then(() => disconnectDialog.value?.close());

onMounted(() => {
  // A reload must not tell the result again.
  if (route.query.result) router.replace({ query: {} });
  load();
});
// The page is kept alive: the result is old news on the next visit.
onDeactivated(() => {
  result.value = '';
});
</script>

<template>
  <p
    v-if="result"
    role="status"
    class="px-4 py-3 mb-0 break-words rounded-xl text-body-main"
    :class="
      result === 'connected'
        ? 'bg-n-teal-3 text-n-teal-11'
        : 'bg-n-amber-3 text-n-amber-11'
    "
    data-testid="google-result"
  >
    {{ t(`GOOGLE_ADS.RESULTS.${result}`) }}
  </p>

  <div
    v-if="isLoading"
    class="flex items-center gap-2 text-n-slate-11 text-body-main"
    data-testid="credential-loading"
  >
    <Spinner />
    {{ t('INTEGRATION_SETTINGS.CREDENTIALS.LOADING') }}
  </div>

  <div
    v-else-if="loadFailed"
    role="alert"
    class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 text-body-main"
    data-testid="credential-load-error"
  >
    <span class="min-w-0 break-words">
      {{ t('INTEGRATION_SETTINGS.CREDENTIALS.LOAD_ERROR') }}
    </span>
    <NextButton
      data-testid="credential-retry"
      :label="t('GOOGLE_ADS.RETRY')"
      slate
      faded
      sm
      @click="load"
    />
  </div>

  <section
    v-else
    class="flex flex-col gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak min-w-0"
    data-testid="google-login"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="mb-0 text-heading-2 text-n-slate-12 break-words">
        {{ t('GOOGLE_ADS.LOGIN.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('GOOGLE_ADS.LOGIN.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="!settings.configured"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-11 text-body-main"
      data-testid="google-not-configured"
    >
      {{ t('GOOGLE_ADS.LOGIN.NOT_CONFIGURED') }}
    </p>

    <div v-if="settings.connected" class="flex flex-col min-w-0 gap-1">
      <p
        class="mb-0 break-words text-body-main"
        :class="isRefused ? 'text-n-ruby-11' : 'text-n-slate-12'"
        data-testid="google-status"
      >
        {{ isRefused ? t('GOOGLE_ADS.LOGIN.REFUSED') : connectedText }}
      </p>
      <p
        v-if="refusalDetail"
        class="mb-0 break-words text-label-small text-n-slate-11"
        data-testid="google-refusal-detail"
      >
        {{ refusalDetail }}
      </p>
    </div>

    <p class="mb-0 text-label-small text-n-slate-11 break-words">
      {{ t('GOOGLE_ADS.LOGIN.PERMISSION_NOTE') }}
    </p>
    <p
      v-if="!settings.connected"
      class="mb-0 text-label-small text-n-slate-11 [overflow-wrap:anywhere]"
      data-testid="google-callback"
    >
      {{ t('GOOGLE_ADS.LOGIN.CALLBACK', { url: settings.callback_url }) }}
    </p>

    <div class="flex flex-wrap gap-2">
      <NextButton
        data-testid="google-connect"
        :label="
          settings.connected
            ? t('GOOGLE_ADS.LOGIN.RECONNECT')
            : t('GOOGLE_ADS.LOGIN.CONNECT')
        "
        :slate="settings.connected && !isRefused"
        :faded="settings.connected && !isRefused"
        :is-loading="busy === 'connect'"
        :disabled="!!busy || !settings.configured"
        @click="connect"
      />
      <NextButton
        v-if="settings.connected"
        data-testid="google-disconnect"
        :label="t('GOOGLE_ADS.LOGIN.DISCONNECT')"
        ruby
        ghost
        :disabled="!!busy"
        @click="disconnectDialog?.open()"
      />
    </div>
    <p
      v-if="error"
      role="alert"
      class="mb-0 break-words text-body-main text-n-ruby-11"
      data-testid="google-error"
    >
      {{ error }}
    </p>

    <Dialog
      ref="disconnectDialog"
      :title="t('GOOGLE_ADS.LOGIN.DISCONNECT_TITLE')"
      :description="t('GOOGLE_ADS.LOGIN.DISCONNECT_DESCRIPTION')"
      :confirm-button-label="t('GOOGLE_ADS.LOGIN.DISCONNECT')"
      :is-loading="busy === 'disconnect'"
      @confirm="disconnect"
    />
  </section>
</template>
