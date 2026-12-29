<script setup>
import { computed, nextTick, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useFunctionKeys } from 'dashboard/composables/useFunctionKeys';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { isWaitingToBeTaken } from 'dashboard/helper/pendingRule';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import GiveBackFlow from './GiveBackFlow.vue';
import { useAiHandoff } from './useAiHandoff';
import { apiErrorMessage } from '../aiAgents/helpers';

// In the header of a conversation where the AI is quiet (it passed the
// conversation to people, or a person answered): an icon beside the badge of
// the messaging window. A click opens why and what to do, as in Atendimento and
// in the strip above the editor (ReplyAssignmentLock): "Devolver para a IA"
// first, which asks for the guidance when the AI has a doubt (needs_guidance,
// decided by the server), then "Assumir" while nobody has it. What the AI could
// not answer only shows while nobody has it: the person who attends sees it when
// giving the guidance (GiveBackFlow). Nothing shows when the account has no AI
// agents or the person cannot see the alerts of the inbox.
const props = defineProps({
  // The number of the conversation shown to people.
  conversationId: { type: [Number, String], default: null },
});

// The header leaves room for the icon only while there is one.
const emit = defineEmits(['shown']);

const { t } = useI18n();
const store = useStore();
const { currentAccount } = useAccount();
const currentChat = useMapGetter('getSelectedChat');
const flow = useTemplateRef('flow');
const popover = useTemplateRef('popover');
const badgeRef = ref(null);
const boxRef = ref(null);
const { handoff, question, hasDoubt, isTaken, canGiveBack, target, load } =
  useAiHandoff(() => props.conversationId);
const isBusy = ref(false);
const isGivingBack = ref(false);
const isPhone = useNarrowTouchScreen();
const buttonClass = computed(() =>
  // On a phone the area that answers to the finger is taller than the button.
  isPhone.value
    ? 'relative after:absolute after:inset-x-0 after:-inset-y-1'
    : ''
);

const isOpen = computed(() => handoff.value?.status === 'open');
const details = computed(() => {
  if (isTaken.value) {
    return t('CRM_AI_AGENTS.SILENCE.TAKEN');
  }
  if (isOpen.value && !canGiveBack.value) {
    return t('CRM_AI_AGENTS.SILENCE.OPEN_TAKE');
  }
  if (isOpen.value) {
    return hasDoubt.value
      ? t('CRM_AI_AGENTS.SILENCE.OPEN_DOUBT')
      : t('CRM_AI_AGENTS.SILENCE.OPEN');
  }
  return t('CRM_AI_AGENTS.SILENCE.ATTENDING');
});
const openQuestion = computed(() =>
  isOpen.value && !isTaken.value ? question.value : ''
);
const status = computed(() =>
  isOpen.value && !isTaken.value
    ? t('CRM_AI_AGENTS.SILENCE.OPEN_SHORT')
    : t('CRM_AI_AGENTS.SILENCE.ATTENDING_SHORT')
);
const title = computed(() => t('CRM_AI_AGENTS.SILENCE.TITLE'));
const summary = computed(
  () => `${title.value}. ${openQuestion.value || status.value}`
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

// Taking it is confirmed first while it can still go back to the AI.
const askToAttend = () => {
  if (!canGiveBack.value) {
    attend();
    return;
  }
  closeBox();
  flow.value.askToTake(target(), {
    needsGuidance: hasDoubt.value,
    untilResolved: isWaitingToBeTaken(
      currentChat.value,
      currentAccount.value?.settings
    ),
  });
};

const openGuidance = () => {
  closeBox();
  flow.value.guide(target());
};

const giveBack = () => {
  closeBox();
  flow.value.giveBack(target(), { needsGuidance: hasDoubt.value });
};

// F8 does what the "Devolver para a IA" button does.
const giveBackByKey = () => {
  if (!canGiveBack.value || isBusy.value || isGivingBack.value) return;
  giveBack();
};
useFunctionKeys({ F8: giveBackByKey });

watch(() => props.conversationId, closeBox);
watch(
  () => Boolean(handoff.value),
  isShown => emit('shown', isShown),
  { immediate: true }
);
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
            v-if="openQuestion"
            data-testid="ai-silence-question"
            class="flex flex-col min-w-0 gap-1 pt-3 mb-0 text-xs leading-5 border-t border-n-weak"
          >
            <span>{{ t('CRM_AI_AGENTS.PENDING_QUESTION.TITLE') }}</span>
            <span class="text-sm break-words text-n-slate-12">
              {{ openQuestion }}
            </span>
          </p>
          <div
            v-if="isOpen || canGiveBack"
            data-testid="ai-silence-actions"
            class="flex flex-wrap items-center gap-2"
          >
            <Button
              v-if="canGiveBack"
              data-testid="ai-silence-give-back"
              sm
              type="button"
              :class="buttonClass"
              :label="t('CRM_AI_AGENTS.GIVE_BACK.OPEN')"
              :is-loading="isGivingBack"
              :disabled="isBusy || isGivingBack"
              @click="giveBack"
            />
            <Button
              v-if="canGiveBack && !hasDoubt"
              data-testid="ai-silence-guide"
              faded
              slate
              sm
              type="button"
              :class="buttonClass"
              :label="t('CRM_AI_AGENTS.GUIDANCE.OPEN_ADD')"
              :aria-label="t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT')"
              :disabled="isBusy || isGivingBack"
              @click="openGuidance"
            />
            <Button
              v-if="isOpen"
              data-testid="ai-silence-attend"
              :faded="canGiveBack"
              :slate="canGiveBack"
              sm
              type="button"
              :class="buttonClass"
              :label="t('CRM_ALERTS.ATTEND')"
              :is-loading="isBusy"
              :disabled="isBusy || isGivingBack"
              @click="askToAttend"
            />
          </div>
        </div>
      </template>
    </Popover>
    <GiveBackFlow
      ref="flow"
      @done="done"
      @failed="load"
      @take="attend"
      @busy="busy => (isGivingBack = busy)"
    />
  </div>
</template>
