<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useEmitter } from 'dashboard/composables/emitter';
import { debounce } from '@chatwoot/utils';
import { frontendURL, conversationUrl } from 'dashboard/helper/URLHelper';
import NextButton from 'dashboard/components-next/button/Button.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import TwilioDialpad from 'dashboard/components/twilioVoiceCall/TwilioDialpad.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';
import {
  useTwilioVoiceCall,
  useTwilioVoiceOrigins,
  TWILIO_VOICE_CALL_EVENTS,
} from 'dashboard/composables/useTwilioVoiceCall';

// Discador: the agent types any number and calls it from one of their
// "Ligação (Twilio)" inboxes, and sees the latest calls of those inboxes
// (with the recording, when the inbox records). The server decides caller ID,
// rules and permissions (preflight); the browser only picks inbox and number.
const { t, locale } = useI18n();
const accountId = useMapGetter('getCurrentAccountId');
const { state: callState, dial } = useTwilioVoiceCall();
const { origins, loadOrigins } = useTwilioVoiceOrigins();

const PREFLIGHT_DELAY = 400;
const MIN_DIGITS = 8;
const MAX_LENGTH = 20;

const originsLoaded = ref(false);
const numberInput = ref(null);
const originId = ref(null);
const number = ref('');
const preflight = ref(null);
const checking = ref(false);

const calls = ref([]);
const loadingCalls = ref(false);
const callsError = ref(false);
const recordings = ref({});

const selectedOrigin = computed(() =>
  origins.value.find(origin => origin.id === originId.value)
);
const digitCount = computed(() => number.value.replace(/\D/g, '').length);
const blockedText = computed(() => {
  const reason = preflight.value?.blocked_reason;
  return reason ? t(`TWILIO_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`) : '';
});
const busy = computed(() => !!callState.active || !!preflight.value?.live_call);
const canCall = computed(
  () =>
    !!originId.value &&
    digitCount.value >= MIN_DIGITS &&
    !!preflight.value &&
    !checking.value &&
    !blockedText.value &&
    !busy.value
);

// Keeps what a person can type in a phone number: digits and one leading +.
const cleanNumber = value => {
  const text = String(value || '').replace(/[^\d+]/g, '');
  const plus = text.startsWith('+') ? '+' : '';
  return `${plus}${text.replace(/\+/g, '')}`.slice(0, MAX_LENGTH);
};

const runPreflight = async () => {
  const to = number.value;
  const inboxId = originId.value;
  if (!inboxId || digitCount.value < MIN_DIGITS) {
    checking.value = false;
    return;
  }
  try {
    const { data } = await TwilioVoiceCallsAPI.preflight({ inboxId, to });
    // Ignore an answer for a number or inbox that changed in the meantime.
    if (to === number.value && inboxId === originId.value) {
      preflight.value = data;
    }
  } catch {
    if (to === number.value) preflight.value = null;
  } finally {
    if (to === number.value) checking.value = false;
  }
};
const schedulePreflight = debounce(runPreflight, PREFLIGHT_DELAY);

watch([number, originId], () => {
  preflight.value = null;
  checking.value = digitCount.value >= MIN_DIGITS && !!originId.value;
  if (checking.value) schedulePreflight();
});

const onInput = event => {
  number.value = cleanNumber(event.target.value);
};
const pressKey = key => {
  if (key === '*' || key === '#') return;
  number.value = cleanNumber(`${number.value}${key}`);
};
const addPlus = () => {
  if (!number.value.startsWith('+'))
    number.value = cleanNumber(`+${number.value}`);
};
const backspace = () => {
  number.value = number.value.slice(0, -1);
};
const clearNumber = () => {
  number.value = '';
};

const startCall = () => {
  if (!canCall.value) return;
  dial({
    inboxId: originId.value,
    to: preflight.value?.number || number.value,
    inboxName: selectedOrigin.value?.name || '',
  });
};

// History -------------------------------------------------------------------

const loadCalls = async () => {
  loadingCalls.value = true;
  callsError.value = false;
  try {
    const { data } = await TwilioVoiceCallsAPI.recent();
    calls.value = data?.payload || [];
  } catch {
    callsError.value = true;
  } finally {
    loadingCalls.value = false;
  }
};

// Live updates: a call of these inboxes started, was answered or ended.
const upsertCall = call => {
  if (!call?.id) return;
  const index = calls.value.findIndex(item => item.id === call.id);
  if (index === -1) {
    calls.value = [call, ...calls.value];
    return;
  }
  const next = [...calls.value];
  next[index] = { ...next[index], ...call };
  calls.value = next;
};
useEmitter(TWILIO_VOICE_CALL_EVENTS.UPDATED, upsertCall);
useEmitter(TWILIO_VOICE_CALL_EVENTS.RINGING, upsertCall);

const callNumber = call =>
  call.direction === 'inbound' ? call.from_number : call.to_number;
const callTitle = call =>
  call.contact?.name ||
  callNumber(call) ||
  t('TWILIO_VOICE_CALL.UNKNOWN_CALLER');
const callSubtitle = call => {
  const value = callNumber(call);
  return value && value !== callTitle(call) ? value : '';
};

const STATUS_ICONS = {
  missed: 'i-ph-phone-x text-n-ruby-11',
  rejected: 'i-ph-phone-x text-n-ruby-11',
  failed: 'i-ph-warning text-n-amber-11',
};
const callIcon = call =>
  STATUS_ICONS[call.status] ||
  (call.direction === 'inbound'
    ? 'i-ph-phone-incoming text-n-teal-11'
    : 'i-ph-phone-outgoing text-n-blue-11');

const statusLabel = call => {
  const known = [
    'ringing',
    'accepting',
    'dialing',
    'in_progress',
    'completed',
    'missed',
    'rejected',
    'failed',
  ];
  const key = known.includes(call.status) ? call.status : 'completed';
  return t(`TWILIO_VOICE_CALL.DIALER.STATUS.${key.toUpperCase()}`);
};

const dateFormatter = computed(() => {
  const options = { dateStyle: 'short', timeStyle: 'short' };
  // Chatwoot locales use underscores (pt_BR); Intl needs pt-BR.
  const tag = String(locale.value || '').replace(/_/g, '-');
  try {
    return new Intl.DateTimeFormat(tag || undefined, options);
  } catch {
    return new Intl.DateTimeFormat(undefined, options);
  }
});
const callTime = call =>
  call.created_at ? dateFormatter.value.format(call.created_at * 1000) : '';
const callDuration = call =>
  call.duration_seconds ? formatCallDuration(call.duration_seconds) : '';

const conversationLink = call =>
  call.conversation_id
    ? frontendURL(
        conversationUrl({
          accountId: accountId.value,
          id: call.conversation_id,
        })
      )
    : '';

const canCallBack = call =>
  !!callNumber(call) && origins.value.some(o => o.id === call.inbox_id);

const callBack = call => {
  originId.value = call.inbox_id;
  number.value = cleanNumber(callNumber(call));
  // Brings the dialer back into view on phones, where the history is below it.
  numberInput.value?.focus();
};

// The recording stays at Twilio; it is streamed by Chatwoot with the agent's
// session, so it is fetched as a file and played from memory. A transferred
// call has one part per agent.
const playRecording = async call => {
  if (recordings.value[call.id]?.urls) return;
  recordings.value = { ...recordings.value, [call.id]: { loading: true } };
  try {
    const parts = Array.from({ length: call.recordings_count || 1 });
    const files = await Promise.all(
      parts.map((_, part) => TwilioVoiceCallsAPI.recording(call.id, part))
    );
    const urls = files.map(({ data }) => URL.createObjectURL(data));
    recordings.value = { ...recordings.value, [call.id]: { urls } };
  } catch {
    recordings.value = { ...recordings.value, [call.id]: { error: true } };
  }
};

onMounted(async () => {
  loadCalls();
  await loadOrigins({ force: true });
  originsLoaded.value = true;
  if (!originId.value) originId.value = origins.value[0]?.id || null;
});

onBeforeUnmount(() => {
  Object.values(recordings.value).forEach(item => {
    (item?.urls || []).forEach(url => URL.revokeObjectURL(url));
  });
});
</script>

<template>
  <CrmPageLayout
    :title="t('TWILIO_VOICE_CALL.DIALER.TITLE')"
    :description="t('TWILIO_VOICE_CALL.DIALER.DESCRIPTION')"
  >
    <div
      class="grid gap-4 md:grid-cols-[20rem_minmax(0,1fr)] items-start min-w-0"
    >
      <section
        class="flex flex-col gap-4 p-4 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
        data-test-id="twilio-dialer"
      >
        <p v-if="!originsLoaded" class="text-sm text-n-slate-11">
          {{ t('TWILIO_VOICE_CALL.OUTBOUND.LOADING') }}
        </p>
        <p
          v-else-if="!origins.length"
          class="text-sm text-n-slate-11"
          data-test-id="twilio-dialer-empty"
        >
          {{ t('TWILIO_VOICE_CALL.DIALER.NO_ORIGINS') }}
        </p>
        <template v-else>
          <div class="flex flex-col gap-1">
            <label
              for="twilio-dialer-origin"
              class="text-xs font-medium text-n-slate-11"
            >
              {{ t('TWILIO_VOICE_CALL.OUTBOUND.ORIGIN') }}
            </label>
            <select
              id="twilio-dialer-origin"
              v-model="originId"
              class="!mb-0 text-sm"
              data-test-id="twilio-dialer-origin"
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

          <div class="flex flex-col gap-1">
            <label
              for="twilio-dialer-number"
              class="text-xs font-medium text-n-slate-11"
            >
              {{ t('TWILIO_VOICE_CALL.DIALER.NUMBER') }}
            </label>
            <div class="flex items-center gap-2">
              <input
                id="twilio-dialer-number"
                ref="numberInput"
                :value="number"
                type="tel"
                inputmode="tel"
                autocomplete="off"
                :maxlength="MAX_LENGTH"
                :placeholder="t('TWILIO_VOICE_CALL.DIALER.NUMBER_PLACEHOLDER')"
                class="!mb-0 flex-1 min-w-0 text-lg tabular-nums"
                data-test-id="twilio-dialer-number"
                @input="onInput"
                @keyup.enter="startCall"
              />
              <NextButton
                v-if="number"
                v-tooltip.top="t('TWILIO_VOICE_CALL.DIALER.BACKSPACE')"
                icon="i-ph-backspace"
                :aria-label="t('TWILIO_VOICE_CALL.DIALER.BACKSPACE')"
                color="slate"
                size="sm"
                variant="ghost"
                data-test-id="twilio-dialer-backspace"
                @click="backspace"
                @dblclick="clearNumber"
              />
            </div>
            <p class="text-xs text-n-slate-11">
              {{ t('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP') }}
            </p>
          </div>

          <TwilioDialpad :disabled-keys="['*', '#']" @press="pressKey" />
          <NextButton
            :label="t('TWILIO_VOICE_CALL.DIALER.PLUS')"
            color="slate"
            size="sm"
            variant="faded"
            :disabled="number.startsWith('+')"
            data-test-id="twilio-dialer-plus"
            @click="addPlus"
          />

          <p v-if="checking" class="text-xs text-n-slate-11">
            {{ t('TWILIO_VOICE_CALL.OUTBOUND.LOADING') }}
          </p>
          <p
            v-else-if="blockedText"
            class="text-sm text-n-amber-11"
            data-test-id="twilio-dialer-blocked"
          >
            {{ blockedText }}
          </p>
          <p
            v-else-if="busy"
            class="text-sm text-n-amber-11"
            data-test-id="twilio-dialer-busy"
          >
            {{ t('TWILIO_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS') }}
          </p>

          <NextButton
            icon="i-ph-phone"
            :label="t('TWILIO_VOICE_CALL.OUTBOUND.CALL_NOW')"
            color="teal"
            :disabled="!canCall"
            class="w-full justify-center"
            data-test-id="twilio-dialer-call"
            @click="startCall"
          />
          <p v-if="selectedOrigin" class="text-xs text-n-slate-11 break-words">
            {{ t('TWILIO_VOICE_CALL.OUTBOUND.RULES') }}
          </p>
        </template>
      </section>

      <section
        class="flex flex-col gap-3 p-4 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
        data-test-id="twilio-dialer-history"
      >
        <div class="flex items-center justify-between gap-2">
          <h2 class="text-base font-medium text-n-slate-12 mb-0">
            {{ t('TWILIO_VOICE_CALL.DIALER.HISTORY') }}
          </h2>
          <NextButton
            v-tooltip.top="t('TWILIO_VOICE_CALL.DIALER.REFRESH')"
            icon="i-ph-arrow-clockwise"
            :aria-label="t('TWILIO_VOICE_CALL.DIALER.REFRESH')"
            color="slate"
            size="sm"
            variant="ghost"
            :is-loading="loadingCalls"
            @click="loadCalls"
          />
        </div>
        <p v-if="callsError" class="text-sm text-n-ruby-11">
          {{ t('TWILIO_VOICE_CALL.DIALER.HISTORY_ERROR') }}
        </p>
        <p
          v-else-if="!loadingCalls && !calls.length"
          class="text-sm text-n-slate-11"
          data-test-id="twilio-dialer-history-empty"
        >
          {{ t('TWILIO_VOICE_CALL.DIALER.HISTORY_EMPTY') }}
        </p>
        <ul v-else class="flex flex-col divide-y divide-n-weak">
          <li
            v-for="call in calls"
            :key="call.id"
            class="flex flex-col gap-2 py-3 min-w-0"
            data-test-id="twilio-dialer-call-row"
          >
            <div class="flex items-start gap-3 min-w-0">
              <span class="size-5 shrink-0 mt-0.5" :class="callIcon(call)" />
              <!-- On phones the date drops under the details, so names and
                   numbers get the whole width instead of breaking mid-number. -->
              <div
                class="flex flex-1 min-w-0 flex-col sm:flex-row sm:items-start sm:gap-3"
              >
                <div class="flex-1 min-w-0">
                  <p
                    class="text-sm font-medium text-n-slate-12 break-words mb-0"
                  >
                    {{ callTitle(call) }}
                  </p>
                  <p
                    v-if="callSubtitle(call)"
                    class="text-xs text-n-slate-11 break-words mb-0"
                  >
                    {{ callSubtitle(call) }}
                  </p>
                  <p class="text-xs text-n-slate-11 break-words mb-0">
                    {{
                      [
                        statusLabel(call),
                        callDuration(call),
                        call.inbox_name,
                        call.agent_name,
                      ]
                        .filter(Boolean)
                        .join(' · ')
                    }}
                  </p>
                </div>
                <span class="text-xs text-n-slate-11 shrink-0 tabular-nums">
                  {{ callTime(call) }}
                </span>
              </div>
            </div>
            <div class="flex flex-wrap items-center gap-2 ltr:pl-8 rtl:pr-8">
              <NextButton
                v-if="canCallBack(call)"
                icon="i-ph-phone"
                :label="t('TWILIO_VOICE_CALL.DIALER.CALL_BACK')"
                color="slate"
                size="xs"
                variant="faded"
                data-test-id="twilio-dialer-call-back"
                @click="callBack(call)"
              />
              <NextButton
                v-if="call.has_recording && !recordings[call.id]?.urls"
                icon="i-ph-play"
                :label="t('TWILIO_VOICE_CALL.DIALER.PLAY_RECORDING')"
                color="slate"
                size="xs"
                variant="faded"
                :is-loading="!!recordings[call.id]?.loading"
                data-test-id="twilio-dialer-play"
                @click="playRecording(call)"
              />
              <router-link
                v-if="conversationLink(call)"
                :to="conversationLink(call)"
                class="text-xs text-n-blue-11 hover:underline"
              >
                {{ t('TWILIO_VOICE_CALL.OPEN_CONVERSATION') }}
              </router-link>
              <span
                v-if="recordings[call.id]?.error"
                class="text-xs text-n-ruby-11"
              >
                {{ t('TWILIO_VOICE_CALL.DIALER.RECORDING_ERROR') }}
              </span>
            </div>
            <audio
              v-for="(url, part) in recordings[call.id]?.urls"
              :key="url"
              :src="url"
              :aria-label="
                t('TWILIO_VOICE_CALL.DIALER.RECORDING_PART', {
                  number: part + 1,
                })
              "
              controls
              :autoplay="part === 0"
              class="w-full h-9"
              data-test-id="twilio-dialer-audio"
            />
          </li>
        </ul>
      </section>
    </div>
  </CrmPageLayout>
</template>
