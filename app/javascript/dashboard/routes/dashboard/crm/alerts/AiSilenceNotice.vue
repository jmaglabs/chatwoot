<script setup>
import { computed, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useFunctionKeys } from 'dashboard/composables/useFunctionKeys';
import { useStore } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import GiveBackDirectDialog from './GiveBackDirectDialog.vue';
import GiveBackGuidanceDialog from './GiveBackGuidanceDialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// Inside a conversation where the AI is quiet (it passed the conversation to
// people, or a person answered): as in Atendimento, "Assumir" while nobody has
// it, and giving it back. With a doubt of the AI (needs_guidance, decided by the
// server) only "Devolver com orientação"; without one, "Devolver à IA" comes
// first. Nothing shows when the account has no AI agents or the person cannot
// see the alerts of the inbox.
const props = defineProps({
  // The number of the conversation shown to people.
  conversationId: { type: [Number, String], default: null },
});

const { t } = useI18n();
const { can } = usePolicy();
const store = useStore();
const guidanceDialog = useTemplateRef('guidanceDialog');
const directDialog = useTemplateRef('directDialog');
const handoff = ref(null);
// Giving it back passes the conversation to the AI. The server says when it can
// no longer go back: a person opened it ("Conversa nova nasce pendente").
const canGiveBack = computed(
  () => can('conversation_assign') && handoff.value?.can_give_back !== false
);
const isBusy = ref(false);
const isGivingBack = ref(false);
// One thin line, like the notice of the messaging window above it: what the AI
// could not answer is cut there, and a click on the line opens it in full. On a
// phone (or a narrow conversation) the buttons go to a second line.
const isPhone = useNarrowTouchScreen();
const isExpanded = ref(false);
const buttonClass = computed(() =>
  // On a phone the area that answers to the finger is taller than the button.
  isPhone.value
    ? 'relative !h-8 !px-3 after:absolute after:inset-x-0 after:-inset-y-1.5'
    : ''
);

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
const question = computed(() => handoff.value?.pending_question || '');
// Only an explicit "no" from the server lets it go back without a text.
const hasDoubt = computed(() => handoff.value?.needs_guidance !== false);
const details = computed(() => {
  if (handoff.value?.can_give_back === false) {
    return t('CRM_AI_AGENTS.SILENCE.TAKEN');
  }
  if (isOpen.value) {
    return hasDoubt.value
      ? t('CRM_AI_AGENTS.SILENCE.OPEN_DOUBT')
      : t('CRM_AI_AGENTS.SILENCE.OPEN');
  }
  return hasDoubt.value
    ? t('CRM_AI_AGENTS.SILENCE.ATTENDING_DOUBT')
    : t('CRM_AI_AGENTS.SILENCE.ATTENDING');
});
const status = computed(() =>
  isOpen.value
    ? t('CRM_AI_AGENTS.SILENCE.OPEN_SHORT')
    : t('CRM_AI_AGENTS.SILENCE.ATTENDING_SHORT')
);
const summary = computed(() => question.value || status.value);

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

const target = () => ({
  kind: 'handoff',
  id: handoff.value.id,
  conversationId: handoff.value.conversation_id,
  question: question.value,
  summary: handoff.value.summary || '',
});

const openGuidance = (chosen = target()) => guidanceDialog.value.open(chosen);

const giveBack = async () => {
  isGivingBack.value = true;
  await directDialog.value.give(target());
  isGivingBack.value = false;
};

// F8 does what the "Devolver à IA" button does, or opens the guidance when
// the AI has a doubt (that button is the only way back then).
const giveBackByKey = () => {
  if (!handoff.value || !canGiveBack.value) return;
  if (isBusy.value || isGivingBack.value) return;
  if (hasDoubt.value) openGuidance();
  else giveBack();
};
useFunctionKeys({ F8: giveBackByKey });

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
// A case the AI opens (or that gets its answer) changes whether it has a doubt.
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, load);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);
</script>

<template>
  <div>
    <div
      v-if="handoff"
      data-testid="ai-silence-notice"
      role="status"
      class="flex flex-wrap items-center min-w-0 mx-2 text-xs rounded-lg gap-x-3 bg-n-slate-3 text-n-slate-12"
      :class="
        isPhone ? 'mt-1.5 px-2.5 pb-1.5' : 'mt-2 ps-3 pe-1.5 py-1 gap-y-1'
      "
    >
      <button
        type="button"
        data-testid="ai-silence-toggle"
        class="flex items-center min-w-0 p-0 gap-1.5 min-h-6 rounded focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand text-xs text-start grow shrink basis-56"
        :aria-expanded="isExpanded ? 'true' : 'false'"
        aria-controls="ai-silence-details"
        @click="isExpanded = !isExpanded"
      >
        <span
          aria-hidden="true"
          class="i-lucide-bell-off size-3.5 shrink-0 text-n-amber-11"
        />
        <span class="font-medium shrink-0">
          {{ t('CRM_AI_AGENTS.SILENCE.TITLE') }}
        </span>
        <!-- Open, all of it is read right below: the line does not repeat it -->
        <template v-if="!isExpanded">
          <span aria-hidden="true" class="shrink-0 text-n-slate-11">·</span>
          <span
            data-testid="ai-silence-summary"
            class="min-w-0 truncate text-n-slate-11"
          >
            {{ summary }}
          </span>
        </template>
        <span
          aria-hidden="true"
          class="i-lucide-chevron-down size-3.5 shrink-0 text-n-slate-10 transition-transform motion-reduce:transition-none"
          :class="{ 'rotate-180': isExpanded }"
        />
      </button>
      <div
        data-testid="ai-silence-actions"
        class="flex items-center gap-1 shrink-0 ms-auto"
        :class="{ 'order-last': isPhone }"
      >
        <Button
          v-if="isOpen"
          data-testid="ai-silence-attend"
          xs
          type="button"
          :class="buttonClass"
          :label="t('CRM_ALERTS.ATTEND')"
          :is-loading="isBusy"
          :disabled="isBusy || isGivingBack"
          @click="attend"
        />
        <Button
          v-if="canGiveBack && !hasDoubt"
          data-testid="ai-silence-give-back"
          ghost
          slate
          xs
          type="button"
          :class="buttonClass"
          :label="t('CRM_AI_AGENTS.GIVE_BACK.OPEN')"
          :is-loading="isGivingBack"
          :disabled="isBusy || isGivingBack"
          @click="giveBack"
        />
        <Button
          v-if="canGiveBack"
          data-testid="ai-silence-guide"
          ghost
          slate
          xs
          type="button"
          :class="buttonClass"
          :label="
            hasDoubt
              ? t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT')
              : t('CRM_AI_AGENTS.GUIDANCE.OPEN_ADD')
          "
          :aria-label="t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT')"
          :disabled="isBusy || isGivingBack"
          @click="openGuidance()"
        />
      </div>
      <div
        v-if="isExpanded"
        id="ai-silence-details"
        data-testid="ai-silence-details"
        class="flex flex-col gap-1.5 pt-0.5 pb-1.5 basis-full min-w-0 text-n-slate-11"
        :class="{ 'ps-5 pe-1.5': !isPhone }"
      >
        <p
          v-if="question"
          data-testid="ai-silence-question"
          class="flex flex-col min-w-0 mb-0 text-xs"
        >
          <span>{{ t('CRM_AI_AGENTS.PENDING_QUESTION.TITLE') }}</span>
          <span class="text-sm break-words text-n-slate-12">
            {{ question }}
          </span>
        </p>
        <p class="mb-0 text-xs break-words">
          {{ details }}
        </p>
      </div>
    </div>
    <GiveBackGuidanceDialog ref="guidanceDialog" @done="done" @failed="load" />
    <GiveBackDirectDialog
      ref="directDialog"
      @done="done"
      @failed="load"
      @guide="openGuidance"
    />
  </div>
</template>
