<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { CALL_STEPS, buildCallSteps } from 'dashboard/helper/whatsappCallSteps';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import SetupStepCard from './components/SetupStepCard.vue';
import VoiceCallCaptureForm from './components/VoiceCallCaptureForm.vue';

// Step-by-step setup of calls of a WhatsApp Cloud API inbox: turn Calling on for
// the number at Meta, receive calls, confirm that calls arrive and (optional)
// make calls and record or transcribe them. The rules of each step are in helper/whatsappCallSteps.js. Meta is
// read and changed on the server with the inbox token, which never reaches the browser.
const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['goToConfiguration']);

const COSTS = ['RECEIVED', 'MADE', 'PERMISSION', 'ALLOWED', 'DAILY', 'BRAKES'];
// Meta codes the screen explains; other errors show Meta's own message.
const META_ERROR_KEYS = {
  190: 'EXPIRED',
  10: 'PERMISSION',
  200: 'PERMISSION',
  138014: 'LOW_QUALITY',
  138015: 'LIMIT',
  138018: 'CALLS_FIELD',
  missing_credentials: 'MISSING',
  network: 'NETWORK',
  sip_still_active: 'SIP_STILL_ON',
  sip_unconfirmed: 'SIP_UNCONFIRMED',
};
const CONFIGURATION_ERRORS = [
  'EXPIRED',
  'PERMISSION',
  'MISSING',
  'CALLS_FIELD',
];

const { t, locale } = useI18n();
const store = useStore();
const { isAdmin } = useAdmin();
const { isModuleOn } = useAccountModules();

const isLoading = ref(true);
const loadFailed = ref(false);
const isSaving = ref(false);
const isRefreshing = ref(false);
const settings = ref({});
const enabled = ref(false);
const outboundEnabled = ref(false);

// Meta: { status: 'ENABLED' | 'DISABLED' | 'UNKNOWN' | 'ERROR', error: { code, message },
// sip: { enabled, servers } }. SIP on: the number is still tied to another calling system.
const meta = ref({ status: null, error: null });
const changeError = ref(null);
const isCheckingMeta = ref(false);
const isChangingMeta = ref(false);

// What the confirmation dialog is about: NUMBER_ON, NUMBER_OFF, SIP_OFF or RECEIVE_OFF.
const confirmKey = ref('NUMBER_ON');
const confirmDialog = ref(null);
const summaryRef = ref(null);

// Off in Super Admin > account > Resources: the server refuses outbound calls,
// so the step is locked; the saved inbox choice is kept.
const outboundResourceOn = computed(() =>
  isModuleOn(FEATURE_FLAGS.WHATSAPP_OUTBOUND_CALLS)
);

const capture = computed(() => settings.value.capture || {});

const sipOn = computed(() => !!meta.value.sip?.enabled);

const progress = computed(() =>
  buildCallSteps({
    metaStatus: meta.value.status,
    sipOn: sipOn.value,
    receiveOn: enabled.value,
    outboundOn: outboundEnabled.value,
    resourceOn: outboundResourceOn.value,
    captureOn: !!(capture.value.record || capture.value.transcribe),
    embeddedSignup: !!settings.value.embedded_signup,
    hasCallsEvent: !!settings.value.last_calls_event_at,
  })
);
const steps = computed(() => progress.value.steps);

// Only the current step starts open; what the user opens or closes is kept
// until the current step changes.
const openByUser = ref({});
const isOpen = key => openByUser.value[key] ?? progress.value.current === key;
const setOpen = (key, value) => {
  openByUser.value = { ...openByUser.value, [key]: value };
};
watch(
  () => progress.value.current,
  () => {
    openByUser.value = {};
  }
);

const statusText = key => {
  const { state, blockedBy } = steps.value[key];
  if (blockedBy === 'resource')
    return t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.RESOURCE_OFF');
  if (key === 'OUTBOUND' && state === 'optional') {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.STATUS_OPTIONAL');
  }
  if (key === 'CAPTURE' && state === 'done') {
    const { record, transcribe } = capture.value;
    const kind = record ? 'RECORDING' : 'TRANSCRIBING';
    return t(
      `WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.STATUS.${record && transcribe ? 'BOTH' : kind}`
    );
  }
  return t(`WHATSAPP_VOICE_CALL.SETTINGS.STATUS.${state.toUpperCase()}`, {
    step: blockedBy,
  });
};

const summaryTitle = computed(() =>
  progress.value.isWorking
    ? t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.WORKING')
    : t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.PROGRESS', {
        ready: progress.value.ready,
        total: progress.value.total,
      })
);

const summaryText = computed(() => {
  const { isWorking, current } = progress.value;
  if (isWorking) {
    const parts = [t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.WORKING_BODY')];
    const outbound = steps.value.OUTBOUND.state;
    if (outbound === 'done')
      parts.push(t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.OUTBOUND_ON'));
    if (outbound === 'optional') {
      parts.push(t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.OUTBOUND_OPTIONAL'));
    }
    return parts.join(' ');
  }
  if (sipOn.value) return t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.SIP_ON');
  if (meta.value.status === 'ERROR')
    return t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.NUMBER_ERROR');
  if (enabled.value && meta.value.status === 'DISABLED') {
    return t('WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.NUMBER_OFF');
  }
  return t(`WHATSAPP_VOICE_CALL.SETTINGS.SUMMARY.NEXT.${current}`);
});

const summaryHasProblem = computed(() =>
  ['NUMBER', 'RECEIVE'].some(key => steps.value[key].state === 'problem')
);
const summaryIcon = computed(() => {
  if (progress.value.isWorking) return 'i-lucide-circle-check text-n-teal-11';
  return summaryHasProblem.value
    ? 'i-lucide-triangle-alert text-n-ruby-11'
    : 'i-lucide-list-checks text-n-blue-11';
});

const metaError = computed(() => {
  if (changeError.value) return changeError.value;
  if (sipOn.value) return null;
  if (meta.value.status === 'UNKNOWN') return { key: 'NO_STATUS' };
  return meta.value.status === 'ERROR' ? meta.value.error || {} : null;
});
const metaErrorKey = computed(() => {
  if (!metaError.value) return null;
  return (
    metaError.value.key || META_ERROR_KEYS[metaError.value.code] || 'GENERIC'
  );
});
const metaErrorText = computed(() =>
  metaErrorKey.value
    ? t(`WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.ERRORS.${metaErrorKey.value}`, {
        message: metaError.value.message || '',
      })
    : ''
);
const showsConfigurationLink = computed(() =>
  CONFIGURATION_ERRORS.includes(metaErrorKey.value)
);
const canEnableMeta = computed(
  () => !sipOn.value && ['DISABLED', 'UNKNOWN'].includes(meta.value.status)
);
const sipText = computed(() => {
  if (!sipOn.value) return '';
  const servers = (meta.value.sip.servers || []).join(', ');
  return servers
    ? t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.NOTICE_SERVER', { servers })
    : t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.NOTICE');
});
// Why a step that is on here does not work.
const problemText = key =>
  t(
    `WHATSAPP_VOICE_CALL.SETTINGS.${sipOn.value ? 'SIP.STEP_PROBLEM' : `${key}.PROBLEM`}`
  );
const numberText = computed(() => {
  if (sipOn.value) return '';
  if (meta.value.status === 'DISABLED')
    return t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.OFF');
  if (meta.value.status !== 'ENABLED') return '';
  const phone = settings.value.phone_number;
  return phone
    ? t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.ON_PHONE', { phone })
    : t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.ON');
});

const lastCallsEventText = computed(() => {
  const value = settings.value.last_calls_event_at;
  if (!value) return '';
  const options = { dateStyle: 'short', timeStyle: 'short' };
  // Chatwoot locales use underscores (pt_BR); Intl needs pt-BR.
  const tag = String(locale.value || '').replace(/_/g, '-');
  let date;
  try {
    date = new Date(value).toLocaleString(tag || undefined, options);
  } catch {
    date = new Date(value).toLocaleString(undefined, options);
  }
  return t('WHATSAPP_VOICE_CALL.SETTINGS.EVENTS.LAST_EVENT', { date });
});

const applySettings = data => {
  settings.value = data;
  enabled.value = !!data.enabled;
  outboundEnabled.value = !!data.outbound_enabled;
};

const fetchSettings = async () => {
  const { data } = await WhatsappVoiceCallsAPI.getSettings(props.inbox.id);
  applySettings(data);
};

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
    changeError.value = null;
    isCheckingMeta.value = false;
  }
};

// Waits for both answers, so no wrong step shows while loading.
const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    await Promise.all([fetchSettings(), checkMeta()]);
  } catch {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const refreshEvents = async () => {
  isRefreshing.value = true;
  try {
    await fetchSettings();
  } catch {
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.LOAD_ERROR'));
  } finally {
    isRefreshing.value = false;
  }
};

const ask = key => {
  confirmKey.value = key;
  confirmDialog.value?.open();
};

const focusSummary = async () => {
  await nextTick();
  summaryRef.value?.focus();
};

// Controls are disabled while saving and may leave the page when the step
// changes: give the focus back, or move it to the title of the same step (a save
// button stays disabled after saving) or to the summary with the next step.
const keepFocus = async action => {
  const trigger = document.activeElement;
  const stepHeader = trigger
    ?.closest('[data-state]')
    ?.querySelector('[data-test-id="setup-step-header"]');
  await action();
  await nextTick();
  if (!trigger || trigger === document.body) return;
  if (trigger.isConnected && !trigger.disabled) trigger.focus();
  else if (trigger.isConnected) stepHeader?.focus();
  else focusSummary();
};

// The server refuses to turn anything on while the number is on SIP.
const isSipConflict = async error => {
  if (error?.response?.data?.error !== 'sip_active') return false;
  useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.REFUSED'));
  await checkMeta();
  return true;
};

const turnSipOff = async () => {
  isChangingMeta.value = true;
  changeError.value = null;
  let changed = false;
  try {
    const { data } = await WhatsappVoiceCallsAPI.turnMetaSipOff(props.inbox.id);
    meta.value = data;
    changed = true;
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.OFF_OK'));
  } catch (error) {
    changeError.value = error?.response?.data?.error || { code: 'network' };
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.OFF_ERROR'));
  } finally {
    isChangingMeta.value = false;
    confirmDialog.value?.close();
  }
  if (changed) focusSummary();
};

const changeMeta = async enable => {
  isChangingMeta.value = true;
  changeError.value = null;
  let changed = false;
  try {
    const { data } = await WhatsappVoiceCallsAPI.setMetaCalling(
      props.inbox.id,
      enable
    );
    meta.value = data;
    changed = data.status !== 'ERROR';
    if (changed) {
      useAlert(
        t(
          `WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.${enable ? 'ENABLED_OK' : 'DISABLED_OK'}`
        )
      );
    }
  } catch (error) {
    // Tied to the other system since the last check: show that instead.
    if (await isSipConflict(error)) return;
    changeError.value = error?.response?.data?.error || { code: 'network' };
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.CHANGE_ERROR'));
    // Meta wants the "calls" field first: show where to subscribe it.
    if (metaErrorKey.value === 'CALLS_FIELD') setOpen('EVENTS', true);
  } finally {
    isChangingMeta.value = false;
    confirmDialog.value?.close();
  }
  if (changed) focusSummary();
};

const saveSettings = async (payload, successKey) => {
  isSaving.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.updateSettings(
      props.inbox.id,
      payload
    );
    applySettings(data);
    // The "Ligar" button reads the flag from the store. Reload only this inbox:
    // `inboxes/get` makes the settings page unmount this tab while it loads.
    store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
    useAlert(t(`WHATSAPP_VOICE_CALL.SETTINGS.${successKey}`));
  } catch (error) {
    if (await isSipConflict(error)) return;
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

// The server turns the other choices (make, record and transcribe calls) off
// together with "Receber ligações".
const saveReceive = value =>
  saveSettings({ enabled: value }, `RECEIVE.${value ? 'ENABLED' : 'DISABLED'}`);

const toggleReceive = value => {
  const { record, transcribe } = capture.value;
  if (!value && (outboundEnabled.value || record || transcribe)) {
    ask('RECEIVE_OFF');
  } else keepFocus(() => saveReceive(value));
};

// Calls made by agents cost per minute at Meta, so they have their own switch.
const toggleOutbound = value =>
  keepFocus(() =>
    saveSettings(
      { outbound_enabled: value },
      `OUTBOUND.${value ? 'ENABLED' : 'DISABLED'}`
    )
  );

const saveCapture = value =>
  keepFocus(() =>
    saveSettings(
      { capture: value },
      `CAPTURE.${value.record || value.transcribe ? 'SAVED' : 'TURNED_OFF'}`
    )
  );

const confirm = async () => {
  if (confirmKey.value === 'SIP_OFF') {
    await turnSipOff();
    return;
  }
  if (confirmKey.value !== 'RECEIVE_OFF') {
    await changeMeta(confirmKey.value === 'NUMBER_ON');
    return;
  }
  await saveReceive(false);
  confirmDialog.value?.close();
  if (!enabled.value) focusSummary();
};

onMounted(load);
</script>

<template>
  <div class="flex flex-col gap-4 py-6">
    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-sm text-n-slate-11"
      role="status"
      data-test-id="whatsapp-calls-loading"
    >
      <Spinner />
      {{ t('WHATSAPP_VOICE_CALL.SETTINGS.LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      class="flex flex-col items-start gap-3 p-4 border rounded-xl border-n-weak"
      role="alert"
      data-test-id="whatsapp-calls-load-error"
    >
      <p class="m-0 text-sm text-n-slate-12">
        {{ t('WHATSAPP_VOICE_CALL.SETTINGS.LOAD_ERROR') }}
      </p>
      <Button
        type="button"
        sm
        faded
        slate
        :label="t('WHATSAPP_VOICE_CALL.SETTINGS.RETRY')"
        data-test-id="whatsapp-calls-load-retry"
        @click="load"
      />
    </div>

    <template v-else>
      <div
        ref="summaryRef"
        class="flex items-start gap-3 p-4 rounded-xl bg-n-alpha-2 outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
        role="status"
        tabindex="-1"
        data-test-id="whatsapp-calls-summary"
      >
        <Icon
          :icon="summaryIcon"
          class="flex-shrink-0 mt-0.5 size-5"
          aria-hidden="true"
        />
        <div class="flex flex-col min-w-0 gap-1">
          <p class="m-0 text-base font-medium break-words text-n-slate-12">
            {{ summaryTitle }}
          </p>
          <p class="m-0 text-sm break-words text-n-slate-11">
            {{ summaryText }}
          </p>
        </div>
      </div>

      <p
        v-if="!isAdmin"
        class="m-0 text-sm text-n-slate-11"
        data-test-id="whatsapp-calls-admin-only"
      >
        {{ t('WHATSAPP_VOICE_CALL.SETTINGS.ADMIN_ONLY') }}
      </p>

      <ol class="flex flex-col gap-3 p-0 m-0 list-none">
        <SetupStepCard
          v-for="(key, index) in CALL_STEPS"
          :key="key"
          :number="index + 1"
          :title="t(`WHATSAPP_VOICE_CALL.SETTINGS.${key}.TITLE`)"
          :state="steps[key].state"
          :status-text="statusText(key)"
          :open="isOpen(key)"
          :data-test-id="`whatsapp-calls-step-${key.toLowerCase()}`"
          @update:open="setOpen(key, $event)"
        >
          <template
            v-if="key === 'RECEIVE' || key === 'OUTBOUND'"
            #action="{ titleId }"
          >
            <Switch
              v-if="key === 'RECEIVE' && steps.RECEIVE.state !== 'now'"
              class="before:absolute before:-inset-3 before:content-['']"
              :model-value="enabled"
              :disabled="isSaving || !isAdmin"
              :aria-labelledby="titleId"
              data-test-id="whatsapp-calls-switch"
              @update:model-value="toggleReceive"
            />
            <Switch
              v-else-if="key === 'OUTBOUND'"
              class="before:absolute before:-inset-3 before:content-['']"
              :model-value="outboundEnabled"
              :disabled="isSaving || !isAdmin"
              :aria-labelledby="titleId"
              data-test-id="whatsapp-outbound-calls-switch"
              @update:model-value="toggleOutbound"
            />
          </template>

          <template v-if="key === 'NUMBER'">
            <p
              v-if="isCheckingMeta"
              class="m-0"
              role="status"
              data-test-id="whatsapp-calls-meta-checking"
            >
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.CHECKING') }}
            </p>
            <template v-else>
              <p
                v-if="numberText"
                class="m-0"
                data-test-id="whatsapp-calls-meta-status"
              >
                {{ numberText }}
              </p>
              <template v-if="sipOn">
                <p
                  class="max-w-full m-0 text-n-ruby-11"
                  role="alert"
                  data-test-id="whatsapp-calls-sip-notice"
                >
                  {{ sipText }}
                </p>
                <p class="m-0" data-test-id="whatsapp-calls-sip-help">
                  {{
                    isAdmin
                      ? t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.HELP')
                      : t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.HELP_AGENT')
                  }}
                </p>
              </template>
              <p
                v-if="canEnableMeta"
                class="m-0"
                data-test-id="whatsapp-calls-meta-requirement"
              >
                {{ t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.REQUIREMENT') }}
                <template v-if="!settings.embedded_signup">
                  {{
                    t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.REQUIREMENT_MANUAL')
                  }}
                </template>
              </p>
              <p
                v-if="metaErrorText"
                class="max-w-full m-0 text-n-ruby-11"
                role="alert"
                data-test-id="whatsapp-calls-meta-error"
              >
                {{ metaErrorText }}
              </p>
            </template>
            <div class="flex flex-wrap items-center gap-2">
              <Button
                v-if="isAdmin && sipOn"
                type="button"
                sm
                class="!h-auto min-h-8 max-w-full py-1.5 [&>span]:whitespace-normal"
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.SIP.TURN_OFF')"
                :is-loading="isChangingMeta"
                :disabled="isCheckingMeta"
                data-test-id="whatsapp-calls-sip-off"
                @click="ask('SIP_OFF')"
              />
              <Button
                v-else-if="isAdmin && canEnableMeta"
                type="button"
                sm
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.ENABLE')"
                :is-loading="isChangingMeta"
                :disabled="isCheckingMeta"
                data-test-id="whatsapp-calls-meta-enable"
                @click="ask('NUMBER_ON')"
              />
              <Button
                v-else-if="isAdmin && meta.status === 'ENABLED'"
                type="button"
                sm
                faded
                ruby
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.DISABLE')"
                :is-loading="isChangingMeta"
                :disabled="isCheckingMeta"
                data-test-id="whatsapp-calls-meta-disable"
                @click="ask('NUMBER_OFF')"
              />
              <Button
                v-if="showsConfigurationLink && !isCheckingMeta"
                type="button"
                sm
                faded
                slate
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.OPEN_CONFIGURATION')"
                data-test-id="whatsapp-calls-meta-configuration"
                @click="emit('goToConfiguration')"
              />
              <Button
                type="button"
                sm
                ghost
                slate
                icon="i-lucide-refresh-cw"
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.RECHECK')"
                :disabled="isCheckingMeta || isChangingMeta"
                data-test-id="whatsapp-calls-meta-recheck"
                @click="checkMeta"
              />
            </div>
          </template>

          <template v-else-if="key === 'RECEIVE'">
            <p
              v-if="steps.RECEIVE.state === 'problem'"
              class="m-0 text-n-ruby-11"
              data-test-id="whatsapp-calls-needs-meta"
            >
              {{ problemText('RECEIVE') }}
            </p>
            <p class="m-0">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.RECEIVE.BODY') }}
            </p>
            <p class="m-0">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.RECEIVE.MISSED') }}
            </p>
            <p class="m-0" data-test-id="whatsapp-calls-payment">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.RECEIVE.PAYMENT') }}
            </p>
            <Button
              v-if="isAdmin && steps.RECEIVE.state === 'now'"
              type="button"
              sm
              :label="t('WHATSAPP_VOICE_CALL.SETTINGS.RECEIVE.TURN_ON')"
              :is-loading="isSaving"
              :disabled="isSaving"
              data-test-id="whatsapp-calls-turn-on"
              @click="toggleReceive(true)"
            />
          </template>

          <template v-else-if="key === 'EVENTS'">
            <p v-if="settings.embedded_signup" class="m-0">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.EVENTS.AUTOMATIC') }}
            </p>
            <p v-else-if="lastCallsEventText" class="m-0">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.EVENTS.CONFIRMED') }}
            </p>
            <p v-else class="m-0" data-test-id="whatsapp-calls-manual-events">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.EVENTS.MANUAL') }}
            </p>
            <p
              class="m-0 text-n-slate-12"
              data-test-id="whatsapp-calls-last-event"
            >
              {{
                lastCallsEventText ||
                t('WHATSAPP_VOICE_CALL.SETTINGS.EVENTS.WAITING')
              }}
            </p>
            <div class="flex flex-wrap items-center gap-2">
              <Button
                v-if="!settings.embedded_signup && !lastCallsEventText"
                type="button"
                sm
                faded
                slate
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.OPEN_CONFIGURATION')"
                data-test-id="whatsapp-calls-open-configuration"
                @click="emit('goToConfiguration')"
              />
              <Button
                type="button"
                sm
                ghost
                slate
                icon="i-lucide-refresh-cw"
                :label="t('WHATSAPP_VOICE_CALL.SETTINGS.NUMBER.RECHECK')"
                :disabled="isRefreshing || isSaving"
                data-test-id="whatsapp-calls-events-recheck"
                @click="refreshEvents"
              />
            </div>
          </template>

          <template v-else-if="key === 'OUTBOUND'">
            <p
              v-if="steps.OUTBOUND.state === 'problem'"
              class="m-0 text-n-ruby-11"
              data-test-id="whatsapp-outbound-calls-warning"
            >
              {{ problemText('OUTBOUND') }}
            </p>
            <p class="m-0">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.BODY') }}
            </p>
            <p class="m-0">
              {{ t('WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.REQUIREMENT') }}
            </p>
          </template>

          <template v-else>
            <p
              v-if="steps.CAPTURE.state === 'problem'"
              class="m-0 text-n-ruby-11"
              data-test-id="whatsapp-calls-capture-problem"
            >
              {{ problemText('CAPTURE') }}
            </p>
            <VoiceCallCaptureForm
              :capture="capture"
              :languages="settings.capture_languages"
              :is-saving="isSaving"
              :disabled="!isAdmin"
              @save="saveCapture"
            />
          </template>
        </SetupStepCard>
      </ol>

      <details class="group" data-test-id="whatsapp-calls-costs">
        <summary
          class="flex items-center gap-1.5 py-2 text-sm font-medium rounded-lg cursor-pointer w-fit list-none text-n-slate-12 outline-none focus-visible:ring-2 focus-visible:ring-n-brand [&::-webkit-details-marker]:hidden"
        >
          <Icon
            icon="i-lucide-chevron-right"
            class="flex-shrink-0 transition-transform size-4 text-n-slate-11 group-open:rotate-90 rtl:rotate-180 motion-reduce:transition-none"
            aria-hidden="true"
          />
          {{ t('WHATSAPP_VOICE_CALL.SETTINGS.COSTS.TITLE') }}
        </summary>
        <ul
          class="flex flex-col gap-2 pt-2 m-0 text-sm list-disc ltr:pl-5 rtl:pr-5 text-n-slate-11"
        >
          <li v-for="item in COSTS" :key="item" class="break-words">
            {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.COSTS.${item}`) }}
          </li>
        </ul>
      </details>
    </template>

    <Dialog
      ref="confirmDialog"
      :type="confirmKey === 'NUMBER_ON' ? 'edit' : 'alert'"
      :title="t(`WHATSAPP_VOICE_CALL.SETTINGS.CONFIRM.${confirmKey}.TITLE`)"
      :description="
        t(`WHATSAPP_VOICE_CALL.SETTINGS.CONFIRM.${confirmKey}.DESCRIPTION`, {
          phone: settings.phone_number || '',
        })
      "
      :confirm-button-label="
        t(`WHATSAPP_VOICE_CALL.SETTINGS.CONFIRM.${confirmKey}.CONFIRM`)
      "
      :is-loading="isChangingMeta || isSaving"
      @confirm="confirm"
    />
  </div>
</template>
