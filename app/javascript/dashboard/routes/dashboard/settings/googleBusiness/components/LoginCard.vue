<script setup>
// The login with Google: connect, connect again and disconnect.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useRequest } from '../useRequest';

const props = defineProps({
  settings: { type: Object, required: true },
});
const emit = defineEmits(['disconnected']);

const { t, locale } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);
const disconnectDialog = ref(null);

const isRefused = computed(() => props.settings.token_status === 'invalid');

const statusText = computed(() => {
  if (isRefused.value) {
    return props.settings.token_error || t('GOOGLE_BUSINESS.LOGIN.REFUSED');
  }
  const date = new Intl.DateTimeFormat(
    String(locale.value || 'en').replace('_', '-'),
    { dateStyle: 'short', timeStyle: 'short' }
  ).format(new Date(props.settings.connected_at));
  const name = props.settings.connected_by;
  return name
    ? t('GOOGLE_BUSINESS.LOGIN.CONNECTED_BY', { date, name })
    : t('GOOGLE_BUSINESS.LOGIN.CONNECTED_AT', { date });
});

const connect = () =>
  request('connect', async () => {
    const { data } = await GoogleBusinessAPI.authorize();
    window.location.assign(data.url);
  });

const disconnect = async () => {
  await request('disconnect', async () => {
    const { data } = await GoogleBusinessAPI.disconnect();
    emit('disconnected', data);
    useAlert(t('GOOGLE_BUSINESS.LOGIN.DISCONNECTED'));
  });
  disconnectDialog.value?.close();
};
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="google-business-login"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h3 class="mb-0 break-words text-heading-2 text-n-slate-12">
        {{ t('GOOGLE_BUSINESS.LOGIN.TITLE') }}
      </h3>
      <p class="mb-0 break-words text-body-main text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.LOGIN.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="!settings.configured"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-12 text-body-main"
      data-testid="google-business-not-configured"
    >
      {{ t('GOOGLE_BUSINESS.LOGIN.NOT_CONFIGURED') }}
    </p>

    <p
      v-if="settings.connected"
      class="mb-0 break-words text-body-main"
      :class="isRefused ? 'text-n-ruby-12' : 'text-n-slate-12'"
      data-testid="google-business-status"
    >
      {{ statusText }}
    </p>
    <p v-else class="mb-0 break-words text-label-small text-n-slate-11">
      {{ t('GOOGLE_BUSINESS.LOGIN.PERMISSION_NOTE') }}
    </p>

    <div class="flex flex-wrap gap-2">
      <NextButton
        data-testid="google-business-connect"
        :label="
          settings.connected
            ? t('GOOGLE_BUSINESS.LOGIN.RECONNECT')
            : t('GOOGLE_BUSINESS.LOGIN.CONNECT')
        "
        :slate="settings.connected && !isRefused"
        :faded="settings.connected && !isRefused"
        :is-loading="busy === 'connect'"
        :disabled="!!busy || !settings.configured"
        @click="connect"
      />
      <NextButton
        v-if="settings.connected"
        data-testid="google-business-disconnect"
        :label="t('GOOGLE_BUSINESS.LOGIN.DISCONNECT')"
        ruby
        ghost
        :disabled="!!busy"
        @click="disconnectDialog?.open()"
      />
    </div>
    <p
      v-if="error"
      role="alert"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-ruby-3 text-n-ruby-12 text-body-main"
      data-testid="google-business-login-error"
    >
      {{ error }}
    </p>

    <Dialog
      ref="disconnectDialog"
      :title="t('GOOGLE_BUSINESS.LOGIN.DISCONNECT_TITLE')"
      :description="t('GOOGLE_BUSINESS.LOGIN.DISCONNECT_DESCRIPTION')"
      :confirm-button-label="t('GOOGLE_BUSINESS.LOGIN.DISCONNECT')"
      :is-loading="busy === 'disconnect'"
      @confirm="disconnect"
    />
  </section>
</template>
