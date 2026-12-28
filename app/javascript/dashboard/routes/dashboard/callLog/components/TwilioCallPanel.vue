<script setup>
import { computed, nextTick, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import CallLogsAPI from 'dashboard/api/callLogs';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CallCaptures from 'dashboard/components-next/message/bubbles/CallCaptures.vue';
import { CALL_SITUATION_STYLES } from '../callSituation';
import { useCallBack } from '../useCallBack';

// A phone call ("Ligação (Twilio)") of "Ligações": it never opens as a conversation, there is
// nothing to answer there. Who, when, how it went, the recording and what the AI did, in one window.
// `request` is { callId } or { conversationId, messageId } (a link to the conversation of the call), or null.
const props = defineProps({
  request: { type: Object, default: null },
});

const emit = defineEmits(['close']);

const { t } = useI18n();
const { can } = usePolicy();
const { accountScopedRoute } = useAccount();
const exactTimestamp = useExactTimestamp();
const { canCallBack, callBack } = useCallBack();

const dialogRef = useTemplateRef('dialogRef');
// A dialog that is already open cannot open again (showModal throws).
const isShown = ref(false);
const call = ref(null);
const isLoading = ref(false);
// 'not_found' (no such call for this person) or 'failed' (try again).
const loadError = ref('');

const title = computed(() =>
  call.value
    ? t('CALL_LOG.PANEL.TITLE', { number: call.value.display_id })
    : t('CALL_LOG.PANEL.TITLE_LOADING')
);
const name = computed(
  () =>
    call.value?.contact?.name || call.value?.number || t('CALL_LOG.ROW.UNKNOWN')
);
const number = computed(() => {
  const value = call.value?.number || call.value?.contact?.phone_number;
  return value && value !== name.value ? value : '';
});
const kind = computed(() => call.value?.direction?.toUpperCase() || '');
const situation = computed(() => CALL_SITUATION_STYLES[call.value?.situation]);
const ai = computed(() => call.value?.ai || null);
const aiTitle = computed(() =>
  ai.value?.agent_name
    ? t('CALL_LOG.PANEL.AI_BY', { name: ai.value.agent_name })
    : t('CALL_LOG.PANEL.AI')
);
const hasCaptures = computed(
  () =>
    can('call_recording') &&
    Boolean(call.value?.recording || call.value?.transcript)
);

let lastLoad = 0;
const load = async () => {
  lastLoad += 1;
  const current = lastLoad;
  isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = await CallLogsAPI.twilioCall(props.request);
    if (current === lastLoad) call.value = data;
  } catch (error) {
    if (current !== lastLoad) return;
    call.value = null;
    loadError.value = error?.response?.status === 404 ? 'not_found' : 'failed';
  } finally {
    if (current === lastLoad) isLoading.value = false;
  }
};

watch(
  () => props.request,
  async request => {
    if (!request) {
      lastLoad += 1;
      if (isShown.value) dialogRef.value?.close();
      return;
    }
    // Another call of the list: nothing of the one before stays on the screen.
    if (call.value && String(call.value.call_id) !== String(request.callId))
      call.value = null;
    await nextTick();
    if (!isShown.value) {
      isShown.value = true;
      dialogRef.value?.open();
    }
    load();
  },
  { immediate: true, deep: true }
);

const contactRoute = computed(() =>
  call.value?.contact
    ? accountScopedRoute('contacts_edit', { contactId: call.value.contact.id })
    : null
);

const onClose = () => {
  isShown.value = false;
  emit('close');
};

const callBackNow = () => {
  callBack(call.value);
  dialogRef.value?.close();
};
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="xl"
    overflow-y-auto
    :title="title"
    :show-confirm-button="false"
    :cancel-button-label="t('CALL_LOG.PANEL.CLOSE')"
    @close="onClose"
  >
    <div class="flex flex-col min-w-0 gap-5" data-testid="twilio-call-panel">
      <p
        v-if="isLoading && !call"
        class="m-0 text-sm text-n-slate-11"
        role="status"
      >
        {{ t('CALL_LOG.PANEL.LOADING') }}
      </p>
      <div
        v-else-if="loadError"
        class="flex flex-col items-start gap-2"
        role="alert"
      >
        <p class="m-0 text-sm break-words text-n-ruby-11">
          {{
            t(
              loadError === 'not_found'
                ? 'CALL_LOG.PANEL.NOT_FOUND'
                : 'CALL_LOG.PANEL.ERROR'
            )
          }}
        </p>
        <Button
          v-if="loadError === 'failed'"
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          :label="t('CALL_LOG.PANEL.RETRY')"
          data-testid="twilio-call-panel-retry"
          @click="load"
        />
      </div>
      <template v-else-if="call">
        <div class="flex items-center min-w-0 gap-3">
          <Avatar
            :name="call.contact?.name || ''"
            :src="call.contact?.thumbnail"
            :size="40"
            hide-offline-status
            class="shrink-0"
          />
          <div class="flex flex-col min-w-0">
            <span
              class="text-sm font-medium break-words text-n-slate-12"
              data-testid="twilio-call-panel-name"
            >
              {{ name }}
            </span>
            <span v-if="number" class="text-xs tabular-nums text-n-slate-11">
              {{ number }}
            </span>
          </div>
        </div>

        <dl class="grid grid-cols-1 m-0 text-sm gap-x-4 gap-y-3 sm:grid-cols-2">
          <div class="flex flex-col min-w-0 gap-0.5">
            <dt class="text-xs text-n-slate-11">
              {{ t('CALL_LOG.COLUMNS.CALL') }}
            </dt>
            <dd class="m-0 break-words text-n-slate-12">
              {{ t(`CALL_LOG.KINDS.${kind}`) }}
              <template v-if="call.inbox">· {{ call.inbox.name }}</template>
            </dd>
          </div>
          <div class="flex flex-col items-start min-w-0 gap-1">
            <dt class="text-xs text-n-slate-11">
              {{ t('CALL_LOG.COLUMNS.SITUATION') }}
            </dt>
            <dd class="flex flex-col items-start gap-1 m-0">
              <span
                v-if="situation"
                class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-medium"
                :class="situation.badge"
              >
                <Icon :icon="situation.icon" class="size-3 shrink-0" />
                {{ t(`CALL_LOG.SITUATIONS.${call.situation.toUpperCase()}`) }}
              </span>
              <span
                v-if="call.agent"
                class="text-xs break-words text-n-slate-11"
              >
                {{ t('CALL_LOG.ROW.AGENT', { name: call.agent.name }) }}
              </span>
              <span
                v-if="call.menu_choice"
                class="text-xs break-words text-n-slate-11"
                data-testid="twilio-call-panel-menu-choice"
              >
                {{ t('CALL_MENUS.CALL.CHOSE', { choice: call.menu_choice }) }}
              </span>
            </dd>
          </div>
          <div class="flex flex-col min-w-0 gap-0.5">
            <dt class="text-xs text-n-slate-11">
              {{ t('CALL_LOG.COLUMNS.WHEN') }}
            </dt>
            <dd class="m-0 text-n-slate-12">
              <time :datetime="new Date(call.created_at * 1000).toISOString()">
                {{ exactTimestamp(call.created_at) }}
              </time>
            </dd>
          </div>
          <div
            v-if="call.duration_seconds !== null"
            class="flex flex-col min-w-0 gap-0.5"
          >
            <dt class="text-xs text-n-slate-11">
              {{ t('CALL_LOG.COLUMNS.DURATION') }}
            </dt>
            <dd class="m-0 tabular-nums text-n-slate-12">
              {{ formatCallDuration(call.duration_seconds) }}
            </dd>
          </div>
        </dl>

        <p
          v-if="call.log"
          class="m-0 text-sm break-words text-n-slate-11"
          data-testid="twilio-call-panel-log"
        >
          {{ call.log }}
        </p>

        <section
          v-if="ai"
          class="flex flex-col gap-2 p-3 rounded-lg bg-n-alpha-2"
          data-testid="twilio-call-panel-ai"
        >
          <h4
            class="flex items-center gap-1.5 m-0 text-sm font-medium text-n-slate-12"
          >
            <Icon icon="i-lucide-sparkles" class="size-4 shrink-0" />
            {{ aiTitle }}
          </h4>
          <div v-if="ai.summary" class="flex flex-col gap-0.5">
            <span class="text-xs text-n-slate-11">
              {{
                t(
                  ai.message_taken
                    ? 'CALL_LOG.PANEL.MESSAGE'
                    : 'CALL_LOG.PANEL.SUMMARY'
                )
              }}
            </span>
            <!-- What was said on the phone: plain text only. -->
            <p
              class="m-0 text-sm break-words whitespace-pre-line text-n-slate-12"
            >
              {{ ai.summary }}
            </p>
          </div>
          <details v-if="call.ai_transcript" class="text-sm">
            <summary class="cursor-pointer text-n-blue-11">
              {{ t('CALL_LOG.PANEL.AI_TRANSCRIPT') }}
            </summary>
            <p
              class="m-0 mt-2 break-words whitespace-pre-line text-n-slate-12"
              data-testid="twilio-call-panel-transcript"
            >
              {{ call.ai_transcript }}
            </p>
          </details>
        </section>

        <CallCaptures
          v-if="hasCaptures"
          :call-id="call.call_id"
          :number="call.display_id"
          :created-at="call.created_at"
          source="twilio"
          :recording="call.recording"
          :transcript="call.transcript"
          :parts="call.recording_parts || 1"
        />

        <div
          v-if="canCallBack(call) || contactRoute"
          class="flex flex-wrap items-center gap-2"
        >
          <Button
            v-if="canCallBack(call)"
            type="button"
            size="sm"
            icon="i-lucide-phone"
            :label="t('CALL_LOG.MENU.CALL_BACK')"
            data-testid="twilio-call-panel-call-back"
            @click="callBackNow"
          />
          <router-link
            v-if="contactRoute"
            :to="contactRoute"
            class="inline-flex items-center gap-1 text-sm font-medium no-underline text-n-blue-11 hover:underline"
            data-testid="twilio-call-panel-contact"
          >
            <Icon icon="i-lucide-user-round" class="size-4 shrink-0" />
            {{ t('CALL_LOG.MENU.CONTACT') }}
          </router-link>
        </div>
      </template>
    </div>
  </Dialog>
</template>
