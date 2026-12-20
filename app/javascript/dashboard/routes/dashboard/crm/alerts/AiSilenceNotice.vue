<script setup>
import { computed, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import GiveBackGuidanceDialog from './GiveBackGuidanceDialog.vue';
import PendingQuestion from './PendingQuestion.vue';
import { apiErrorMessage } from '../aiAgents/helpers';
import { ACTION_CLASS, LABEL_CLASS } from './alertActions';

// Inside a conversation where the AI is quiet (it passed the conversation to
// people, or a person answered): as in Atendimento, "Assumir" while
// nobody has it, and "Devolver à IA com orientação" (always with a text, there
// is no giving back without guidance). Nothing shows when the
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
// Phone: a strip of one line of text plus the two small buttons; the full
// text opens with "Ver mais", so the notice does not take the messages' room.
const isCompact = useNarrowTouchScreen();
const isExpanded = ref(false);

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

const attend = async () => {
  isBusy.value = true;
  try {
    await CrmAiAgentsAPI.acknowledgeHandoff(handoff.value.id);
    useAlert(t('CRM_ALERTS.ATTENDED'));
    store.dispatch('crmAlerts/fetchSummary');
    load();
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
    question: handoff.value.pending_question || '',
    summary: handoff.value.summary || '',
  });

const onHandoffUpdated = data => {
  const id = data?.handoff?.conversation_id;
  if (!id || String(id) === String(props.conversationId)) load();
};

watch(
  () => props.conversationId,
  () => {
    isExpanded.value = false;
    load();
  },
  { immediate: true }
);
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, onHandoffUpdated);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);
</script>

<template>
  <div>
    <div
      v-if="handoff && isCompact"
      data-testid="ai-silence-notice"
      role="status"
      class="flex flex-col min-w-0 gap-1.5 px-2.5 py-1.5 mx-2 mt-1.5 rounded-lg outline outline-1 -outline-offset-1 outline-n-amber-6 bg-n-amber-2"
    >
      <button
        type="button"
        data-testid="ai-silence-toggle"
        class="flex items-start w-full min-w-0 gap-1.5 p-0 text-xs text-start"
        :aria-expanded="isExpanded"
        @click="isExpanded = !isExpanded"
      >
        <span
          aria-hidden="true"
          class="i-lucide-bell-off size-3.5 mt-px shrink-0 text-n-amber-11"
        />
        <span
          data-testid="ai-silence-summary"
          class="flex-1 min-w-0 break-words text-n-slate-12"
          :class="{ 'line-clamp-1': !isExpanded }"
        >
          <span class="font-medium">
            {{ t('CRM_AI_AGENTS.SILENCE.SHORT_TITLE') }}
          </span>
          <template v-if="handoff.pending_question">
            ·
            <span class="text-n-amber-11">
              {{ t('CRM_AI_AGENTS.PENDING_QUESTION.TITLE') }}:
            </span>
            {{ handoff.pending_question }}
          </template>
        </span>
        <span class="shrink-0 font-medium underline text-n-amber-11">
          {{
            isExpanded
              ? t('CRM_AI_AGENTS.SILENCE.SHOW_LESS')
              : t('CRM_AI_AGENTS.SILENCE.SHOW_MORE')
          }}
        </span>
      </button>
      <p
        v-if="isExpanded"
        data-testid="ai-silence-details"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        <span class="block font-medium text-n-slate-12">
          {{ t('CRM_AI_AGENTS.SILENCE.TITLE') }}
        </span>
        {{
          isOpen
            ? t('CRM_AI_AGENTS.SILENCE.OPEN')
            : t('CRM_AI_AGENTS.SILENCE.ATTENDING')
        }}
      </p>
      <div data-testid="ai-silence-actions" class="flex min-w-0 gap-1.5">
        <Button
          v-if="isOpen"
          data-testid="ai-silence-attend"
          xs
          type="button"
          class="flex-1 min-w-0 !h-auto min-h-7 py-1"
          :is-loading="isBusy"
          :disabled="isBusy"
          @click="attend"
        >
          <span :class="LABEL_CLASS">{{ t('CRM_ALERTS.ATTEND') }}</span>
        </Button>
        <Button
          data-testid="ai-silence-guide"
          :variant="isOpen ? 'faded' : 'solid'"
          :color="isOpen ? 'slate' : 'blue'"
          xs
          type="button"
          class="min-w-0 !h-auto min-h-7 py-1"
          :class="isOpen ? 'flex-[2]' : 'flex-1'"
          :disabled="isBusy"
          @click="openGuidance"
        >
          <span :class="LABEL_CLASS">
            {{ t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT') }}
          </span>
        </Button>
      </div>
    </div>
    <!-- The wide end padding is the place of the contact button (SidepanelSwitch), which floats over this corner -->
    <div
      v-else-if="handoff"
      data-testid="ai-silence-notice"
      role="status"
      class="flex flex-wrap items-center min-w-0 gap-x-3 gap-y-2 ps-3 pe-14 py-2 mx-2 mt-2 rounded-lg outline outline-1 -outline-offset-1 outline-n-amber-6 bg-n-amber-2"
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
        <PendingQuestion
          v-if="handoff.pending_question"
          :question="handoff.pending_question"
          compact
          class="mt-1"
          data-testid="ai-silence-question"
        />
      </div>
      <div
        data-testid="ai-silence-actions"
        class="grid w-full gap-2 sm:w-auto"
        :class="isOpen ? 'grid-cols-2' : 'grid-cols-1'"
      >
        <Button
          v-if="isOpen"
          data-testid="ai-silence-attend"
          size="sm"
          type="button"
          :class="ACTION_CLASS"
          :is-loading="isBusy"
          :disabled="isBusy"
          @click="attend"
        >
          <span :class="LABEL_CLASS">{{ t('CRM_ALERTS.ATTEND') }}</span>
        </Button>
        <Button
          data-testid="ai-silence-guide"
          :variant="isOpen ? 'faded' : 'solid'"
          :color="isOpen ? 'slate' : 'blue'"
          size="sm"
          type="button"
          :class="ACTION_CLASS"
          :disabled="isBusy"
          @click="openGuidance"
        >
          <span :class="LABEL_CLASS">
            {{ t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT') }}
          </span>
        </Button>
      </div>
    </div>
    <GiveBackGuidanceDialog ref="guidanceDialog" @done="done" @failed="load" />
  </div>
</template>
