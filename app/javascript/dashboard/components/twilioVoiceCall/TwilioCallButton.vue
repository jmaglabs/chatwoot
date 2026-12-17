<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  useTwilioVoiceCall,
  useTwilioVoiceOrigins,
} from 'dashboard/composables/useTwilioVoiceCall';

// "Ligar" in the conversation header: calls the contact through a "Ligação (Twilio)" inbox.
// In a voice inbox conversation it calls from that inbox; elsewhere the agent picks the number.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  inbox: { type: Object, default: () => ({}) },
  contact: { type: Object, default: null },
  // Icon only, for narrow headers (phones): the label comes back as tooltip and aria-label.
  compact: { type: Boolean, default: false },
});

const { t } = useI18n();
const { state: callState, dial } = useTwilioVoiceCall();
const { origins, loadOrigins } = useTwilioVoiceOrigins();

const dialogRef = ref(null);
const loading = ref(false);
const status = ref(null);
const originId = ref(null);

const isVoiceInbox = computed(
  () => props.inbox?.channel_type === INBOX_TYPES.TWILIO_VOICE
);

const showLabel = computed(() => isVoiceInbox.value && !props.compact);

const visible = computed(() => {
  if (!origins.value.length) return false;
  if (isVoiceInbox.value) {
    return origins.value.some(origin => origin.id === props.inbox.id);
  }
  return !!props.contact?.phone_number;
});

const selectedOrigin = computed(() =>
  origins.value.find(origin => origin.id === originId.value)
);

const blockedText = computed(() => {
  const reason = status.value?.blocked_reason;
  return reason ? t(`TWILIO_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`) : '';
});

const busy = computed(() => !!status.value?.live_call || !!callState.active);

const canCall = computed(
  () =>
    !!status.value &&
    !loading.value &&
    !status.value.blocked_reason &&
    !busy.value
);

const loadStatus = async () => {
  if (!originId.value) return;
  loading.value = true;
  try {
    const { data } = await TwilioVoiceCallsAPI.preflight({
      inboxId: originId.value,
      conversationId: props.conversationId,
    });
    status.value = data;
  } catch (error) {
    if (error?.response?.status === 404) {
      status.value = { blocked_reason: 'not_inbox_member' };
    } else {
      status.value = null;
      useAlert(t('TWILIO_VOICE_CALL.OUTBOUND.LOAD_ERROR'));
    }
  } finally {
    loading.value = false;
  }
};

const selectOrigin = id => {
  originId.value = Number(id);
  status.value = null;
  loadStatus();
};

const openPanel = () => {
  const defaultOrigin = isVoiceInbox.value
    ? props.inbox.id
    : origins.value[0]?.id;
  dialogRef.value?.open();
  selectOrigin(defaultOrigin);
};

const startCall = () => {
  if (!canCall.value) return;
  dialogRef.value?.close();
  dial({
    inboxId: originId.value,
    conversationId: props.conversationId,
    contact: props.contact,
    inboxName: selectedOrigin.value?.name || '',
  });
};

onMounted(loadOrigins);
</script>

<template>
  <template v-if="visible">
    <NextButton
      v-tooltip.top="showLabel ? '' : t('TWILIO_VOICE_CALL.OUTBOUND.TOOLTIP')"
      icon="i-ph-phone-call"
      :label="showLabel ? t('TWILIO_VOICE_CALL.OUTBOUND.BUTTON') : ''"
      :aria-label="t('TWILIO_VOICE_CALL.OUTBOUND.TOOLTIP')"
      color="slate"
      size="sm"
      variant="faded"
      :disabled="!!callState.active"
      data-test-id="twilio-call-button"
      @click="openPanel"
    />
    <Dialog
      ref="dialogRef"
      :title="t('TWILIO_VOICE_CALL.OUTBOUND.TITLE')"
      :confirm-button-label="t('TWILIO_VOICE_CALL.OUTBOUND.CALL_NOW')"
      :disable-confirm-button="!canCall"
      width="md"
      @confirm="startCall"
    >
      <div class="flex flex-col gap-4 text-sm">
        <div v-if="origins.length > 1" class="flex flex-col gap-1">
          <label
            for="twilio-call-origin"
            class="text-xs font-medium text-n-slate-11"
          >
            {{ t('TWILIO_VOICE_CALL.OUTBOUND.ORIGIN') }}
          </label>
          <select
            id="twilio-call-origin"
            :value="originId"
            class="!mb-0 text-sm"
            data-test-id="twilio-call-origin"
            @change="selectOrigin($event.target.value)"
          >
            <option
              v-for="origin in origins"
              :key="origin.id"
              :value="origin.id"
            >
              {{ `${origin.name} (${origin.phone_number})` }}
            </option>
          </select>
        </div>
        <p
          v-if="selectedOrigin"
          class="text-n-slate-11 break-words"
          data-test-id="twilio-call-from"
        >
          {{
            t('TWILIO_VOICE_CALL.OUTBOUND.FROM', {
              name: selectedOrigin.name,
              number: selectedOrigin.phone_number,
            })
          }}
        </p>

        <p v-if="loading" class="text-n-slate-11">
          {{ t('TWILIO_VOICE_CALL.OUTBOUND.LOADING') }}
        </p>
        <template v-else-if="status">
          <p
            v-if="blockedText"
            class="text-n-amber-11"
            data-test-id="twilio-call-blocked"
          >
            {{ blockedText }}
          </p>
          <template v-else>
            <p
              class="font-medium text-n-slate-12 break-all"
              data-test-id="twilio-call-number"
            >
              {{
                t('TWILIO_VOICE_CALL.OUTBOUND.TO', { number: status.number })
              }}
            </p>
            <p v-if="busy" class="text-n-amber-11">
              {{ t('TWILIO_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS') }}
            </p>
          </template>
        </template>
        <p class="text-xs text-n-slate-11">
          {{ t('TWILIO_VOICE_CALL.OUTBOUND.RULES') }}
        </p>
      </div>
    </Dialog>
  </template>
</template>
