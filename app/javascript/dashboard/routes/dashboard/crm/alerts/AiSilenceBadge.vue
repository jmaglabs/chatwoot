<script setup>
import { computed, nextTick, ref, useTemplateRef, watch } from 'vue';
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
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import GiveBackDirectDialog from './GiveBackDirectDialog.vue';
import GiveBackGuidanceDialog from './GiveBackGuidanceDialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// In the header of a conversation where the AI is quiet (it passed the
// conversation to people, or a person answered): an icon beside the badge of
// the messaging window. A click opens why and what to do: as in Atendimento, "Assumir" while nobody has
// it, and giving it back. With a doubt of the AI (needs_guidance, decided by the
// server) only "Devolver com orientação"; without one, "Devolver à IA" comes
// first. Nothing shows when the account has no AI agents or the person cannot
// see the alerts of the inbox.
const props = defineProps({
  // The number of the conversation shown to people.
  conversationId: { type: [Number, String], default: null },
});

// The header leaves room for the icon only while there is one.
const emit = defineEmits(['shown']);

const { t } = useI18n();
const { can } = usePolicy();
const store = useStore();
const guidanceDialog = useTemplateRef('guidanceDialog');
const directDialog = useTemplateRef('directDialog');
const popover = useTemplateRef('popover');
const badgeRef = ref(null);
const boxRef = ref(null);
const handoff = ref(null);
// Giving it back passes the conversation to the AI. The server says when it can
// no longer go back: a person opened it ("Conversa nova nasce pendente").
const canGiveBack = computed(
  () => can('conversation_assign') && handoff.value?.can_give_back !== false
);
const isBusy = ref(false);
const isGivingBack = ref(false);
const isPhone = useNarrowTouchScreen();
const buttonClass = computed(() =>
  // On a phone the area that answers to the finger is taller than the button.
  isPhone.value
    ? 'relative after:absolute after:inset-x-0 after:-inset-y-1'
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
const title = computed(() => t('CRM_AI_AGENTS.SILENCE.TITLE'));
const summary = computed(
  () => `${title.value}. ${question.value || status.value}`
);

// The box is drawn at the end of the page: the focus goes into it and comes
// back to the icon when it closes.
const focusBox = async () => {
  await nextTick();
  boxRef.value?.focus({ preventScroll: true });
};
const returnFocus = () => {
  if (boxRef.value?.contains(document.activeElement)) badgeRef.value?.focus();
};
const closeBox = () => popover.value?.hide();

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
    closeBox();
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

const openGuidance = (chosen = target()) => {
  closeBox();
  guidanceDialog.value.open(chosen);
};

const giveBack = async () => {
  closeBox();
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
    // The icon of the conversation before never answers for this one.
    handoff.value = null;
    closeBox();
    load();
  },
  { immediate: true }
);
watch(
  () => Boolean(handoff.value),
  isShown => emit('shown', isShown),
  { immediate: true }
);
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, onHandoffUpdated);
// A case the AI opens (or that gets its answer) changes whether it has a doubt.
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, load);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);
</script>

<template>
  <div class="contents">
    <span role="status" class="sr-only">{{ handoff ? summary : '' }}</span>
    <Popover
      v-if="handoff"
      ref="popover"
      class="shrink-0"
      @show="focusBox"
      @hide="returnFocus"
    >
      <template #default="{ isOpen: isBoxOpen }">
        <button
          ref="badgeRef"
          v-tooltip.bottom="isBoxOpen ? '' : summary"
          type="button"
          data-testid="ai-silence-badge"
          class="inline-flex items-center justify-center p-0 rounded-lg size-8 text-n-amber-11"
          :class="
            isOpen
              ? 'bg-n-amber-3 hover:bg-n-amber-4'
              : 'bg-n-alpha-2 hover:bg-n-alpha-3'
          "
          aria-haspopup="dialog"
          :aria-expanded="isBoxOpen"
          :aria-label="summary"
        >
          <Icon icon="i-lucide-bell-off" class="shrink-0 size-4" />
        </button>
      </template>
      <template #content>
        <div
          ref="boxRef"
          role="dialog"
          tabindex="-1"
          :aria-label="title"
          data-testid="ai-silence-details"
          class="flex flex-col w-full gap-3 p-4 text-xs leading-5 md:w-80 text-start text-n-slate-11 focus:outline-none"
        >
          <div class="flex flex-col gap-1">
            <span class="font-medium text-n-amber-11">{{ title }}</span>
            <span data-testid="ai-silence-text" class="break-words">
              {{ details }}
            </span>
          </div>
          <p
            v-if="question"
            data-testid="ai-silence-question"
            class="flex flex-col min-w-0 gap-1 pt-3 mb-0 text-xs leading-5 border-t border-n-weak"
          >
            <span>{{ t('CRM_AI_AGENTS.PENDING_QUESTION.TITLE') }}</span>
            <span class="text-sm break-words text-n-slate-12">
              {{ question }}
            </span>
          </p>
          <div
            v-if="isOpen || canGiveBack"
            data-testid="ai-silence-actions"
            class="flex flex-wrap items-center gap-2"
          >
            <Button
              v-if="isOpen"
              data-testid="ai-silence-attend"
              sm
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
              faded
              slate
              sm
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
              faded
              slate
              sm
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
        </div>
      </template>
    </Popover>
    <GiveBackGuidanceDialog ref="guidanceDialog" @done="done" @failed="load" />
    <GiveBackDirectDialog
      ref="directDialog"
      @done="done"
      @failed="load"
      @guide="openGuidance"
    />
  </div>
</template>
