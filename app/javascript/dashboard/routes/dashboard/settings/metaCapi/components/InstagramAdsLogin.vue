<script setup>
// The Instagram login of the account also reads the ad costs, without a pasted
// token. Says which inbox it is, what is missing, and reconnects that same inbox.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import instagramClient from 'dashboard/api/channel/instagramClient';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  // { inbox_id, inbox_name, status: ok | missing | expired | unchecked }
  login: { type: Object, required: true },
  permission: { type: String, default: '' },
  // Meta refused the last request or lists no ad account: reconnecting may solve it.
  offerReconnect: { type: Boolean, default: false },
  // Where Meta brings the person back: the Meta page or, when empty, the inbox.
  returnTo: { type: String, default: 'meta_ads' },
});
const emit = defineEmits(['checked']);

const { t } = useI18n();

const busy = ref('');
const error = ref('');

const isOk = computed(() => props.login.status === 'ok');
const isUnchecked = computed(() => props.login.status === 'unchecked');
const showReconnect = computed(
  () => props.offerReconnect || !(isOk.value || isUnchecked.value)
);

const run = async (key, action, fallback) => {
  if (busy.value) return;
  busy.value = key;
  error.value = '';
  try {
    await action();
  } catch (e) {
    error.value = e?.response?.data?.message || t(fallback);
  } finally {
    busy.value = '';
  }
};

const check = () =>
  run(
    'check',
    async () => {
      const { data } = await MetaCapiAPI.checkToken();
      emit('checked', data);
    },
    'META_CAPI.SAVE_ERROR'
  );

const reconnect = () =>
  run(
    'reconnect',
    async () => {
      const { data } = await instagramClient.generateAuthorization({
        inbox_id: props.login.inbox_id,
        ...(props.returnTo ? { return_to: props.returnTo } : {}),
      });
      window.location.href = data.url;
    },
    'INBOX_MGMT.ADD.INSTAGRAM.ERROR_AUTH'
  );

onMounted(() => {
  if (isUnchecked.value) check();
});
</script>

<template>
  <div class="flex flex-col items-start gap-3" data-testid="meta-ads-login">
    <p
      class="text-body-main mb-0 break-words"
      :class="
        isOk
          ? 'text-n-slate-11'
          : 'w-full rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3'
      "
      data-testid="meta-ads-login-status"
    >
      {{
        t(`META_CAPI.ADS.LOGIN.STATUSES.${login.status}`, {
          inbox: login.inbox_name,
          permission,
        })
      }}
    </p>
    <p
      v-if="showReconnect"
      class="text-label-small text-n-slate-11 mb-0 break-words"
      data-testid="meta-ads-login-help"
    >
      {{ t('META_CAPI.ADS.LOGIN.RECONNECT_HELP', { permission }) }}
    </p>
    <div v-if="showReconnect || isUnchecked" class="flex flex-wrap gap-2">
      <NextButton
        v-if="showReconnect"
        data-testid="meta-ads-login-reconnect"
        :label="t('META_CAPI.ADS.LOGIN.RECONNECT')"
        :is-loading="busy === 'reconnect'"
        :disabled="!!busy"
        @click="reconnect"
      />
      <NextButton
        v-if="isUnchecked"
        data-testid="meta-ads-login-check"
        :label="t('META_CAPI.ADS.LOGIN.CHECK')"
        slate
        faded
        :is-loading="busy === 'check'"
        :disabled="!!busy"
        @click="check"
      />
    </div>
    <p
      v-if="error"
      role="alert"
      class="text-body-main text-n-ruby-11 mb-0 break-words"
      data-testid="meta-ads-login-error"
    >
      {{ error }}
    </p>
  </div>
</template>
