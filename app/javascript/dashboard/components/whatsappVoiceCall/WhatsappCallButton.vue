<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { useWhatsappVoiceCall } from 'dashboard/composables/useWhatsappVoiceCall';

// "Ligar" in the conversation header of a WhatsApp Cloud API inbox with outbound calls on.
// Shows the customer's call permission (Meta), lets the agent ask for it and starts the call.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  inbox: { type: Object, default: () => ({}) },
  contact: { type: Object, default: null },
  // Icon only, for narrow headers (phones): the label comes back as tooltip and aria-label.
  compact: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const { state: callState, dial } = useWhatsappVoiceCall();

const dialogRef = ref(null);
const loading = ref(false);
const requesting = ref(false);
const status = ref(null);
const requestText = ref('');

const visible = computed(() => props.inbox?.whatsapp_outbound_calls === true);

const formatDate = timestamp => {
  if (!timestamp) return '';
  return new Date(timestamp * 1000).toLocaleString(locale.value, {
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
};

const blockedText = computed(() => {
  const reason = status.value?.blocked_reason;
  return reason ? t(`WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`) : '';
});

const permissionText = computed(() => {
  const data = status.value;
  if (!data || data.blocked_reason) return '';
  const permission = data.permission?.status;
  const request = data.request;
  if (permission === 'permanent') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.PERMANENT');
  }
  if (permission === 'temporary') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.TEMPORARY', {
      date: formatDate(data.permission.expires_at),
    });
  }
  if (request?.state === 'pending') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUESTED', {
      date: formatDate(request.requested_at),
    });
  }
  if (request?.state === 'rejected') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REJECTED', {
      date: formatDate(request.responded_at),
    });
  }
  if (request?.state === 'failed') {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUEST_FAILED');
  }
  return t('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.NONE');
});

const permissionTone = computed(() => {
  const permission = status.value?.permission?.status;
  if (['permanent', 'temporary'].includes(permission)) return 'text-n-teal-11';
  if (status.value?.request?.state === 'rejected') return 'text-n-ruby-11';
  return 'text-n-slate-12';
});

const hasPermission = computed(() =>
  ['permanent', 'temporary'].includes(status.value?.permission?.status)
);

const canRequest = computed(
  () =>
    !!status.value &&
    !status.value.blocked_reason &&
    status.value.can_request_permission &&
    status.value.messaging_window_open &&
    status.value.permission?.status !== 'permanent'
);

const requestHint = computed(() => {
  const data = status.value;
  if (!data || data.blocked_reason || hasPermission.value) return '';
  if (!data.messaging_window_open) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.WINDOW_CLOSED');
  }
  if (!data.can_request_permission && data.permission) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LIMIT_REACHED');
  }
  return '';
});

const canCall = computed(
  () =>
    !!status.value &&
    !status.value.blocked_reason &&
    status.value.can_start_call &&
    !status.value.live_call &&
    !callState.active
);

const callHint = computed(() => {
  const data = status.value;
  if (!data || data.blocked_reason) return '';
  if (data.live_call || callState.active) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS');
  }
  if (hasPermission.value && !data.can_start_call) {
    return t('WHATSAPP_VOICE_CALL.OUTBOUND.CALL_LIMIT');
  }
  return '';
});

const loadStatus = async () => {
  loading.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.outboundStatus(
      props.conversationId
    );
    status.value = data;
  } catch (error) {
    if (error?.response?.status === 403) {
      status.value = { blocked_reason: 'not_inbox_member' };
    } else {
      status.value = null;
      useAlert(t('WHATSAPP_VOICE_CALL.OUTBOUND.LOAD_ERROR'));
    }
  } finally {
    loading.value = false;
  }
};

const openPanel = () => {
  status.value = null;
  requestText.value = t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.DEFAULT_TEXT');
  dialogRef.value?.open();
  loadStatus();
};

const requestPermission = async () => {
  if (!canRequest.value || requesting.value) return;
  requesting.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.requestPermission(
      props.conversationId,
      requestText.value.trim()
    );
    status.value = data.status;
    useAlert(t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.SENT'));
  } catch (error) {
    const reason = error?.response?.data?.error;
    useAlert(
      reason
        ? t(`WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`)
        : t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.ERROR')
    );
  } finally {
    requesting.value = false;
  }
};

const startCall = () => {
  if (!canCall.value) return;
  dialogRef.value?.close();
  dial({
    conversationId: props.conversationId,
    contact: props.contact,
    inboxName: props.inbox?.name || '',
  });
};
</script>

<template>
  <template v-if="visible">
    <NextButton
      v-tooltip.top="compact ? t('WHATSAPP_VOICE_CALL.OUTBOUND.BUTTON') : ''"
      icon="i-ph-phone"
      :label="compact ? '' : t('WHATSAPP_VOICE_CALL.OUTBOUND.BUTTON')"
      :aria-label="t('WHATSAPP_VOICE_CALL.OUTBOUND.BUTTON')"
      color="slate"
      size="sm"
      variant="faded"
      :disabled="!!callState.active"
      data-test-id="whatsapp-call-button"
      @click="openPanel"
    />
    <Dialog
      ref="dialogRef"
      :title="t('WHATSAPP_VOICE_CALL.OUTBOUND.TITLE')"
      :confirm-button-label="t('WHATSAPP_VOICE_CALL.OUTBOUND.CALL_NOW')"
      :disable-confirm-button="!canCall"
      width="md"
      @confirm="startCall"
    >
      <div class="flex flex-col gap-4 text-sm">
        <p v-if="loading" class="text-n-slate-11">
          {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.LOADING') }}
        </p>
        <template v-else-if="status">
          <p
            v-if="blockedText"
            class="text-n-amber-11"
            data-test-id="whatsapp-call-blocked"
          >
            {{ blockedText }}
          </p>
          <template v-else>
            <p
              :class="permissionTone"
              class="font-medium"
              data-test-id="whatsapp-call-permission"
            >
              {{ permissionText }}
            </p>
            <p v-if="status.meta_error" class="text-n-ruby-11">
              {{
                t('WHATSAPP_VOICE_CALL.OUTBOUND.META_ERROR', {
                  message: status.meta_error,
                })
              }}
            </p>
            <p v-if="callHint" class="text-n-amber-11">{{ callHint }}</p>

            <div
              v-if="status.permission?.status !== 'permanent'"
              class="flex flex-col gap-2"
            >
              <label
                for="whatsapp-call-request-text"
                class="text-xs font-medium text-n-slate-11"
              >
                {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LABEL') }}
              </label>
              <textarea
                id="whatsapp-call-request-text"
                v-model="requestText"
                rows="3"
                maxlength="1024"
                class="!mb-0 text-sm"
                :disabled="!canRequest"
              />
              <p v-if="requestHint" class="text-xs text-n-slate-11">
                {{ requestHint }}
              </p>
              <NextButton
                type="button"
                icon="i-ph-paper-plane-tilt"
                :label="t('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.BUTTON')"
                color="blue"
                size="sm"
                variant="faded"
                :disabled="!canRequest || !requestText.trim()"
                :is-loading="requesting"
                data-test-id="whatsapp-call-request"
                @click="requestPermission"
              />
            </div>
          </template>
          <p class="text-xs text-n-slate-11">
            {{ t('WHATSAPP_VOICE_CALL.OUTBOUND.RULES') }}
          </p>
        </template>
      </div>
    </Dialog>
  </template>
</template>
