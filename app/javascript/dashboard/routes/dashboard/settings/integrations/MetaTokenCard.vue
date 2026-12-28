<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { metaTokenStatus } from './credentials';

// Integrações > Meta: the access token the Conversions API and the ad costs
// use. Save, check with Meta, replace and remove, as the Meta page had. The
// token is write-only: the API answers whether one is saved and its end.
const { t, locale } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);
const busy = ref(false);
const error = ref('');
const newToken = ref('');
const replacingToken = ref(false);
const removeDialog = ref(null);

const formatDate = value => {
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(
    String(locale.value || 'en').replace('_', '-'),
    {
      dateStyle: 'short',
      timeStyle: 'short',
    }
  ).format(date);
};

const adsOnly = computed(
  () => !settings.value?.module_enabled && !!settings.value?.ads
);
const tokenStatus = computed(() => metaTokenStatus(settings.value));
const tokenRefused = computed(() =>
  ['invalid', 'missing_permission'].includes(tokenStatus.value)
);
const permissions = computed(() =>
  [
    ...(adsOnly.value ? [] : settings.value?.required_permissions || []),
    settings.value?.ads?.required_permission,
  ]
    .filter(Boolean)
    .join(', ')
);
const showTokenInput = computed(
  () => !settings.value?.token_configured || replacingToken.value
);

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await MetaCapiAPI.getSettings();
    settings.value = data;
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const run = async (request, successMessage) => {
  if (busy.value) return false;
  busy.value = true;
  error.value = '';
  try {
    const { data } = await request();
    settings.value = data;
    if (successMessage) useAlert(successMessage);
    return true;
  } catch (e) {
    error.value = e?.response?.data?.message || t('META_CAPI.SAVE_ERROR');
    return false;
  } finally {
    busy.value = false;
  }
};

const saveToken = async () => {
  const token = newToken.value.trim();
  if (!token) return;
  const saved = await run(() => MetaCapiAPI.updateSettings({ token }));
  if (saved) {
    newToken.value = '';
    replacingToken.value = false;
  }
};

const cancelReplace = () => {
  newToken.value = '';
  replacingToken.value = false;
};

const checkToken = () => run(() => MetaCapiAPI.checkToken());

const confirmRemoveToken = async () => {
  const removed = await run(
    () => MetaCapiAPI.updateSettings({ remove_token: true }),
    t('META_CAPI.TOKEN.REMOVED')
  );
  if (removed) removeDialog.value?.close();
};

onMounted(load);
</script>

<template>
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
    class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
    data-testid="credential-load-error"
  >
    <span class="min-w-0 break-words">
      {{ t('INTEGRATION_SETTINGS.CREDENTIALS.LOAD_ERROR') }}
    </span>
    <NextButton
      data-testid="credential-retry"
      :label="t('INTEGRATION_SETTINGS.SERPER.RETRY')"
      slate
      faded
      sm
      @click="load"
    />
  </div>

  <section
    v-else
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4 min-w-0"
    data-testid="meta-token"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-2 text-n-slate-12 mb-0 break-words">
        {{ t('META_CAPI.TOKEN.TITLE') }}
      </h3>
      <p class="text-body-main text-n-slate-11 mb-0 break-words">
        {{ t('META_CAPI.TOKEN.DESCRIPTION') }}
      </p>
      <p
        v-if="settings.ads?.login?.status === 'ok'"
        class="text-body-main text-n-slate-11 mb-0 break-words"
        data-testid="meta-token-login"
      >
        {{
          t('META_CAPI.TOKEN.ADS_LOGIN', {
            inbox: settings.ads.login.inbox_name,
          })
        }}
      </p>
    </div>
    <div class="flex flex-col gap-1 text-body-main min-w-0">
      <span
        class="break-words"
        :class="tokenRefused ? 'text-n-ruby-11' : 'text-n-slate-12'"
        data-testid="meta-token-status"
      >
        {{ t(`META_CAPI.TOKEN.STATUSES.${tokenStatus}`) }}
      </span>
      <span
        v-if="settings.token_configured && settings.token_hint"
        class="text-n-slate-11 break-words"
        data-testid="meta-token-hint"
      >
        {{
          t('INTEGRATION_SETTINGS.CREDENTIALS.ADS.TOKEN_HINT', {
            hint: settings.token_hint,
          })
        }}
      </span>
      <span
        v-if="settings.token_error && tokenStatus !== 'ok'"
        class="text-n-slate-11 break-words"
        data-testid="meta-token-error"
      >
        {{ settings.token_error }}
      </span>
      <span
        v-if="settings.token_checked_at"
        class="text-n-slate-11 break-words"
      >
        {{
          t('META_CAPI.TOKEN.CHECKED_AT', {
            date: formatDate(settings.token_checked_at),
          })
        }}
      </span>
      <span class="text-label-small text-n-slate-11 [overflow-wrap:anywhere]">
        {{ t('META_CAPI.TOKEN.PERMISSIONS', { list: permissions }) }}
      </span>
    </div>

    <form
      v-if="showTokenInput"
      class="flex flex-col gap-2"
      data-testid="meta-token-form"
      @submit.prevent="saveToken"
    >
      <Input
        v-model="newToken"
        type="password"
        autocomplete="off"
        data-testid="meta-token-input"
        :label="t('META_CAPI.TOKEN.LABEL')"
        :placeholder="t('META_CAPI.TOKEN.PLACEHOLDER')"
      />
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="submit"
          data-testid="meta-token-save"
          :label="t('META_CAPI.TOKEN.SAVE')"
          :is-loading="busy"
          :disabled="!newToken.trim() || busy"
        />
        <NextButton
          v-if="replacingToken"
          type="button"
          data-testid="meta-token-cancel"
          :label="t('META_CAPI.TOKEN.CANCEL')"
          slate
          ghost
          @click="cancelReplace"
        />
      </div>
    </form>
    <div v-else class="flex flex-wrap gap-2">
      <NextButton
        data-testid="meta-token-check"
        :label="t('META_CAPI.TOKEN.CHECK')"
        slate
        faded
        :is-loading="busy"
        :disabled="busy"
        @click="checkToken"
      />
      <NextButton
        data-testid="meta-token-replace"
        :label="t('META_CAPI.TOKEN.REPLACE')"
        slate
        ghost
        @click="replacingToken = true"
      />
      <NextButton
        data-testid="meta-token-remove"
        :label="t('META_CAPI.TOKEN.REMOVE')"
        ruby
        ghost
        :disabled="busy"
        @click="removeDialog?.open()"
      />
    </div>
    <p
      v-if="error"
      role="alert"
      class="text-body-main text-n-ruby-11 mb-0 break-words"
      data-testid="meta-token-save-error"
    >
      {{ error }}
    </p>

    <Dialog
      ref="removeDialog"
      :title="t('META_CAPI.TOKEN.REMOVE_TITLE')"
      :description="t('META_CAPI.TOKEN.REMOVE_DESCRIPTION')"
      :confirm-button-label="t('META_CAPI.TOKEN.REMOVE_CONFIRM')"
      :is-loading="busy"
      @confirm="confirmRemoveToken"
    />
  </section>
</template>
