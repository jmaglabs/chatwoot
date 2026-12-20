<script setup>
import { computed, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import GiveBackGuidanceDialog from './GiveBackGuidanceDialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// Inside a conversation where the AI is quiet (it passed the conversation to
// people, or a person answered): gives it back to the AI from here, with or
// without guidance, as in the Central de alertas. Nothing shows when the
// account has no AI agents or the person cannot see the alerts of the inbox.
const props = defineProps({
  // The number of the conversation shown to people.
  conversationId: { type: [Number, String], default: null },
});

const { t } = useI18n();
const store = useStore();
const guidanceDialog = useTemplateRef('guidanceDialog');
const handoff = ref(null);
const isBusy = ref(false);

let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  const id = props.conversationId;
  if (!id) {
    handoff.value = null;
    return;
  }
  try {
    const { data } = await CrmAiAgentsAPI.getHandoffs({ conversation_id: id });
    if (request !== lastRequest) return;
    handoff.value = (data.payload || [])[0] || null;
  } catch (error) {
    if (request === lastRequest) handoff.value = null;
  }
};

const isOpen = computed(() => handoff.value?.status === 'open');

const done = () => {
  handoff.value = null;
  store.dispatch('crmAlerts/fetchSummary');
  load();
};

const giveBack = async () => {
  isBusy.value = true;
  try {
    const { data } = await CrmAiAgentsAPI.resolveHandoff(handoff.value.id);
    useAlert(
      data?.payload?.ai_active === false
        ? t('CRM_AI_AGENTS.HANDOFFS.NO_AI_IN_INBOX')
        : t('CRM_AI_AGENTS.HANDOFFS.GIVEN_BACK')
    );
    done();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ALERTS.ERROR')));
    load();
  } finally {
    isBusy.value = false;
  }
};

const openGuidance = () =>
  guidanceDialog.value.open({
    kind: 'handoff',
    id: handoff.value.id,
    conversationId: handoff.value.conversation_id,
  });

const onHandoffUpdated = data => {
  const id = data?.handoff?.conversation_id;
  if (!id || String(id) === String(props.conversationId)) load();
};

watch(() => props.conversationId, load, { immediate: true });
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, onHandoffUpdated);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);
</script>

<template>
  <div>
    <div
      v-if="handoff"
      data-testid="ai-silence-notice"
      role="status"
      class="flex flex-wrap items-center min-w-0 gap-x-3 gap-y-2 px-3 py-2 mx-2 mt-2 rounded-lg outline outline-1 -outline-offset-1 outline-n-amber-6 bg-n-amber-2"
    >
      <span
        aria-hidden="true"
        class="i-lucide-bell-off size-4 shrink-0 text-n-amber-11"
      />
      <div class="flex flex-col min-w-0 gap-0.5 grow shrink basis-48">
        <span class="text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AGENTS.SILENCE.TITLE') }}
        </span>
        <span class="text-xs break-words text-n-slate-11">
          {{
            isOpen
              ? t('CRM_AI_AGENTS.SILENCE.OPEN')
              : t('CRM_AI_AGENTS.SILENCE.ATTENDING')
          }}
        </span>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <Button
          data-testid="ai-silence-give-back"
          :label="t('CRM_AI_AGENTS.HANDOFFS.GIVE_BACK')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :is-loading="isBusy"
          :disabled="isBusy"
          @click="giveBack"
        />
        <Button
          data-testid="ai-silence-guide"
          :label="t('CRM_AI_AGENTS.GUIDANCE.OPEN')"
          icon="i-lucide-message-square-text"
          size="sm"
          type="button"
          :disabled="isBusy"
          @click="openGuidance"
        />
      </div>
    </div>
    <GiveBackGuidanceDialog
      ref="guidanceDialog"
      @done="done"
      @failed="load"
    />
  </div>
</template>
