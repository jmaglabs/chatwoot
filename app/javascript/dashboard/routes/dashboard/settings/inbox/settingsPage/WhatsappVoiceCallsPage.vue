<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

// "Receber ligações" and "Fazer ligações" switches of a WhatsApp Cloud API inbox,
// the steps to turn Calling on at Meta, and the Calling status of the number at Meta
// (read and changed on the server with the inbox token, which never reaches the browser).
const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['goToConfiguration']);

const { t, locale } = useI18n();
const store = useStore();
const { isAdmin } = useAdmin();
const { isModuleOn } = useAccountModules();
const isLoading = ref(true);
const isSaving = ref(false);
const enabled = ref(false);
const outboundEnabled = ref(false);
const settings = ref({});

// Meta: { status: 'ENABLED' | 'DISABLED' | 'UNKNOWN' | 'ERROR', error: { code, message } }.
const meta = ref({ status: null, error: null });
const isCheckingMeta = ref(false);
const isChangingMeta = ref(false);
const pendingMetaEnable = ref(true);
const confirmDialog = ref(null);

const STEPS = ['NUMBER', 'WEBHOOK', 'ENABLE', 'LIMITS', 'AGENTS'];
// Meta codes the screen explains in Portuguese; other errors show Meta's own message.
const META_ERROR_KEYS = {
  190: 'EXPIRED',
  10: 'PERMISSION',
  200: 'PERMISSION',
  missing_credentials: 'MISSING',
  network: 'NETWORK',
};
const CONFIGURATION_ERRORS = ['EXPIRED', 'PERMISSION', 'MISSING'];

const metaErrorMessage = error =>
  t(
    `WHATSAPP_VOICE_CALL.SETTINGS.META.ERRORS.${META_ERROR_KEYS[error?.code] || 'GENERIC'}`,
    { message: error?.message || '' }
  );

const metaErrorKey = computed(() => {
  if (meta.value.status === 'UNKNOWN') return 'NO_STATUS';
  if (meta.value.status !== 'ERROR') return null;
  return META_ERROR_KEYS[meta.value.error?.code] || 'GENERIC';
});

const metaErrorText = computed(() => {
  if (metaErrorKey.value === 'NO_STATUS') {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.META.ERRORS.NO_STATUS');
  }
  return metaErrorKey.value ? metaErrorMessage(meta.value.error) : '';
});

const metaStatusLabel = computed(() => {
  if (meta.value.status === 'ENABLED') {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.META.ENABLED');
  }
  if (meta.value.status === 'DISABLED') {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.META.DISABLED');
  }
  return t('WHATSAPP_VOICE_CALL.SETTINGS.META.UNKNOWN');
});

const metaStatusClass = computed(() => {
  if (meta.value.status === 'ENABLED') return 'bg-n-teal-3 text-n-teal-11';
  if (meta.value.status === 'DISABLED') return 'bg-n-slate-3 text-n-slate-11';
  return 'bg-n-amber-3 text-n-amber-11';
});

const metaIsDisabled = computed(() => meta.value.status === 'DISABLED');
const canChangeMeta = computed(
  () => isAdmin.value && ['ENABLED', 'DISABLED'].includes(meta.value.status)
);
const showsConfigurationLink = computed(() =>
  CONFIGURATION_ERRORS.includes(metaErrorKey.value)
);

// Off in Super Admin > account > Resources: the server refuses outbound calls,
// so the switch is locked and shows as off; the saved inbox choice is kept.
const outboundResourceOn = computed(() =>
  isModuleOn(FEATURE_FLAGS.WHATSAPP_OUTBOUND_CALLS)
);

const outboundWarning = computed(() => {
  if (!outboundResourceOn.value) {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.RESOURCE_OFF');
  }
  if (!enabled.value) {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.NEEDS_RECEIVE');
  }
  if (metaIsDisabled.value) {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.NEEDS_META');
  }
  return '';
});

const lastCallsEventText = computed(() => {
  const value = settings.value.last_calls_event_at;
  if (!value) return t('WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.NO_EVENT');
  const options = { dateStyle: 'short', timeStyle: 'short' };
  // Chatwoot locales use underscores (pt_BR); Intl needs pt-BR.
  const tag = String(locale.value || '').replace(/_/g, '-');
  let date;
  try {
    date = new Date(value).toLocaleString(tag || undefined, options);
  } catch {
    date = new Date(value).toLocaleString(undefined, options);
  }
  return t('WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.LAST_EVENT', { date });
});

const confirmKey = computed(() =>
  pendingMetaEnable.value ? 'CONFIRM_ENABLE' : 'CONFIRM_DISABLE'
);

const checkMeta = async () => {
  isCheckingMeta.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.getMetaStatus(props.inbox.id);
    meta.value = data;
  } catch (error) {
    meta.value = {
      status: 'ERROR',
      error: error?.response?.data?.error || { code: 'network' },
    };
  } finally {
    isCheckingMeta.value = false;
  }
};

const askMetaChange = enable => {
  pendingMetaEnable.value = enable;
  confirmDialog.value?.open();
};

const changeMeta = async () => {
  const enable = pendingMetaEnable.value;
  isChangingMeta.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.setMetaCalling(
      props.inbox.id,
      enable
    );
    meta.value = data;
    useAlert(
      t(
        enable
          ? 'WHATSAPP_VOICE_CALL.SETTINGS.META.ENABLED_OK'
          : 'WHATSAPP_VOICE_CALL.SETTINGS.META.DISABLED_OK'
      )
    );
  } catch (error) {
    const metaError = error?.response?.data?.error;
    useAlert(
      metaError
        ? metaErrorMessage(metaError)
        : t('WHATSAPP_VOICE_CALL.SETTINGS.META.CHANGE_ERROR')
    );
  } finally {
    isChangingMeta.value = false;
    confirmDialog.value?.close();
  }
};

const load = async () => {
  isLoading.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.getSettings(props.inbox.id);
    settings.value = data;
    enabled.value = !!data.enabled;
    outboundEnabled.value = !!data.outbound_enabled;
  } catch {
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const save = async value => {
  enabled.value = value;
  isSaving.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.updateSettings(
      props.inbox.id,
      { enabled: value }
    );
    settings.value = data;
    enabled.value = !!data.enabled;
    outboundEnabled.value = !!data.outbound_enabled;
    store.dispatch('inboxes/get').catch(() => {});
    useAlert(
      t(
        data.enabled
          ? 'WHATSAPP_VOICE_CALL.SETTINGS.ENABLED'
          : 'WHATSAPP_VOICE_CALL.SETTINGS.DISABLED'
      )
    );
  } catch {
    enabled.value = !value;
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

// Calls made by agents cost per minute at Meta, so they have their own switch.
const saveOutbound = async value => {
  outboundEnabled.value = value;
  isSaving.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.updateSettings(
      props.inbox.id,
      { outbound_enabled: value }
    );
    settings.value = data;
    outboundEnabled.value = !!data.outbound_enabled;
    // The "Ligar" button reads the flag from the inbox list.
    store.dispatch('inboxes/get').catch(() => {});
    useAlert(
      t(
        data.outbound_enabled
          ? 'WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.ENABLED'
          : 'WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.DISABLED'
      )
    );
  } catch {
    outboundEnabled.value = !value;
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

onMounted(() => {
  load();
  checkMeta();
});
</script>

<template>
  <div class="flex flex-col gap-6 py-6">
    <Spinner v-if="isLoading" />
    <template v-else>
      <div
        class="flex items-start justify-between gap-4 rounded-xl border border-n-weak p-4"
      >
        <div class="flex flex-col gap-1">
          <h3 class="text-base font-medium text-n-slate-12">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.TITLE') }}
          </h3>
          <p class="text-sm text-n-slate-11">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.DESCRIPTION') }}
          </p>
          <p
            v-if="enabled && metaIsDisabled"
            class="text-sm text-n-amber-11"
            data-test-id="whatsapp-calls-needs-meta"
          >
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.NEEDS_META') }}
          </p>
        </div>
        <Switch
          :model-value="enabled"
          :disabled="isSaving"
          data-test-id="whatsapp-calls-switch"
          @update:model-value="save"
        />
      </div>

      <div
        class="flex items-start justify-between gap-4 rounded-xl border border-n-weak p-4"
      >
        <div class="flex flex-col gap-1">
          <h3 class="text-base font-medium text-n-slate-12">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.TITLE') }}
          </h3>
          <p class="text-sm text-n-slate-11">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.DESCRIPTION') }}
          </p>
          <p class="text-sm text-n-slate-11">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.COST') }}
          </p>
          <p class="text-sm text-n-slate-11">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.LIMITS') }}
          </p>
          <p
            v-if="outboundWarning"
            class="text-sm text-n-amber-11"
            data-test-id="whatsapp-outbound-calls-warning"
          >
            {{ outboundWarning }}
          </p>
        </div>
        <Switch
          :model-value="outboundEnabled && enabled && outboundResourceOn"
          :disabled="isSaving || !enabled || !outboundResourceOn"
          data-test-id="whatsapp-outbound-calls-switch"
          @update:model-value="saveOutbound"
        />
      </div>

      <div class="flex flex-col gap-3">
        <h4 class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_VOICE_CALL.SETTINGS.HOW_TO_TITLE') }}
        </h4>
        <ol class="flex flex-col gap-3 list-decimal ltr:pl-5 rtl:pr-5">
          <li v-for="step in STEPS" :key="step" class="text-sm text-n-slate-11">
            <span class="font-medium text-n-slate-12">
              {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.STEPS.${step}.TITLE`) }}
            </span>
            {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.STEPS.${step}.BODY`) }}
            <template v-if="step === 'WEBHOOK'">
              <span v-if="settings.embedded_signup" class="block mt-1">
                {{ t('WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.AUTOMATIC') }}
              </span>
              <span class="block mt-1">
                <Button
                  type="button"
                  link
                  blue
                  sm
                  class="!h-auto !p-0"
                  :label="
                    t(
                      'WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.OPEN_CONFIGURATION'
                    )
                  "
                  data-test-id="whatsapp-calls-open-configuration"
                  @click="emit('goToConfiguration')"
                />
              </span>
              <span
                class="block mt-1 text-xs text-n-slate-10"
                data-test-id="whatsapp-calls-last-event"
              >
                {{ lastCallsEventText }}
              </span>
            </template>
            <div
              v-if="step === 'ENABLE'"
              class="flex flex-col gap-3 mt-2 rounded-xl border border-n-weak p-4"
              data-test-id="whatsapp-calls-meta-card"
            >
              <div class="flex flex-wrap items-center justify-between gap-2">
                <span class="text-sm font-medium text-n-slate-12">
                  {{ t('WHATSAPP_VOICE_CALL.SETTINGS.META.TITLE') }}
                </span>
                <span
                  v-if="isCheckingMeta"
                  class="text-xs text-n-slate-11"
                  data-test-id="whatsapp-calls-meta-checking"
                >
                  {{ t('WHATSAPP_VOICE_CALL.SETTINGS.META.CHECKING') }}
                </span>
                <span
                  v-else-if="meta.status"
                  class="rounded-md px-2 py-0.5 text-xs font-medium"
                  :class="metaStatusClass"
                  data-test-id="whatsapp-calls-meta-status"
                >
                  {{ metaStatusLabel }}
                </span>
              </div>
              <p
                v-if="!isCheckingMeta && metaErrorText"
                class="text-sm text-n-amber-11 break-words"
                data-test-id="whatsapp-calls-meta-error"
              >
                {{ metaErrorText }}
              </p>
              <div class="flex flex-wrap items-center gap-2">
                <template v-if="canChangeMeta && !isCheckingMeta">
                  <Button
                    v-if="metaIsDisabled"
                    type="button"
                    sm
                    :label="t('WHATSAPP_VOICE_CALL.SETTINGS.META.ENABLE')"
                    :is-loading="isChangingMeta"
                    data-test-id="whatsapp-calls-meta-enable"
                    @click="askMetaChange(true)"
                  />
                  <Button
                    v-else
                    type="button"
                    sm
                    faded
                    ruby
                    :label="t('WHATSAPP_VOICE_CALL.SETTINGS.META.DISABLE')"
                    :is-loading="isChangingMeta"
                    data-test-id="whatsapp-calls-meta-disable"
                    @click="askMetaChange(false)"
                  />
                </template>
                <Button
                  v-if="showsConfigurationLink && !isCheckingMeta"
                  type="button"
                  sm
                  faded
                  slate
                  :label="
                    t(
                      'WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.OPEN_CONFIGURATION'
                    )
                  "
                  data-test-id="whatsapp-calls-meta-configuration"
                  @click="emit('goToConfiguration')"
                />
                <Button
                  type="button"
                  sm
                  ghost
                  slate
                  icon="i-lucide-refresh-cw"
                  :label="t('WHATSAPP_VOICE_CALL.SETTINGS.META.RECHECK')"
                  :disabled="isCheckingMeta || isChangingMeta"
                  data-test-id="whatsapp-calls-meta-recheck"
                  @click="checkMeta"
                />
              </div>
              <p
                v-if="!isAdmin"
                class="text-xs text-n-slate-10"
                data-test-id="whatsapp-calls-meta-admin-only"
              >
                {{ t('WHATSAPP_VOICE_CALL.SETTINGS.META.ADMIN_ONLY') }}
              </p>
            </div>
          </li>
        </ol>
      </div>
    </template>

    <Dialog
      ref="confirmDialog"
      :type="pendingMetaEnable ? 'edit' : 'alert'"
      :title="t(`WHATSAPP_VOICE_CALL.SETTINGS.META.${confirmKey}.TITLE`)"
      :description="
        t(`WHATSAPP_VOICE_CALL.SETTINGS.META.${confirmKey}.DESCRIPTION`, {
          phone: settings.phone_number || '',
        })
      "
      :confirm-button-label="
        t(`WHATSAPP_VOICE_CALL.SETTINGS.META.${confirmKey}.CONFIRM`)
      "
      :is-loading="isChangingMeta"
      @confirm="changeMeta"
    />
  </div>
</template>
