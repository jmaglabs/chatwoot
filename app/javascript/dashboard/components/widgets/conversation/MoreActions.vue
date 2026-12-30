<script setup>
import { computed, onUnmounted, ref } from 'vue';
import { useToggle } from '@vueuse/core';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { emitter } from 'shared/helpers/mitt';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useUISettings } from 'dashboard/composables/useUISettings';
import {
  useCopilotDot,
  COPILOT_OPEN_SOURCES,
} from 'dashboard/composables/useCopilotDot';
import EmailTranscriptModal from './EmailTranscriptModal.vue';
import ExportConversationDialog from './ExportConversationDialog.vue';
import ConversationExportsDialog from './ConversationExportsDialog.vue';
import ResolveAction from '../../buttons/ResolveAction.vue';
import ButtonV4 from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import { requestAnalysis } from 'dashboard/routes/dashboard/crm/attendance/analysisRequest';
import { CLOSED_STATUSES } from 'dashboard/routes/dashboard/crm/attendance/pendingAnalysis';

import {
  CMD_MUTE_CONVERSATION,
  CMD_SEND_TRANSCRIPT,
  CMD_UNMUTE_CONVERSATION,
} from 'dashboard/helper/commandbar/events';

// The conversation comes from the store. On a phone (compact) the header
// keeps only icons: snooze, "mark as pending" and the contact and Copilot
// panels (the floating side switch is hidden there) come into this menu.
const props = defineProps({
  compact: { type: Boolean, default: false },
});

const store = useStore();
const { t } = useI18n();
const { isModuleOn } = useAccountModules();
const { can } = usePolicy();
const { refusesStatus } = useAttendanceWindows();
const isAdmin = computed(
  () => store.getters.getCurrentRole === 'administrator'
);

const [showEmailActionsModal, toggleEmailModal] = useToggle(false);
const [showActionsDropdown, toggleDropdown] = useToggle(false);
const exportDialogRef = ref(null);
const exportsHistoryRef = ref(null);
const resolveActionRef = ref(null);
const { uiSettings, updateUISettings } = useUISettings();
const { openCopilot } = useCopilotDot();

const currentChat = computed(() => store.getters.getSelectedChat);
const autoTranslate = computed(() => store.getters.getAutoTranslate);

const isCaptainOn = computed(() =>
  store.getters['accounts/isFeatureEnabledonAccount'](
    store.getters.getCurrentAccountId,
    FEATURE_FLAGS.CAPTAIN
  )
);

const compactMenuItems = () => {
  const items = [
    {
      icon: 'i-ph-user-bold',
      label: t('CONVERSATION.SIDEBAR.CONTACT'),
      action: 'contact_panel',
      value: 'contact_panel',
    },
  ];
  if (isCaptainOn.value) {
    items.push({
      icon: 'i-woot-captain',
      label: t('CONVERSATION.SIDEBAR.COPILOT'),
      action: 'copilot_panel',
      value: 'copilot_panel',
    });
  }
  if (resolveActionRef.value?.showAdditionalActions) {
    items.push({
      icon: 'i-lucide-alarm-clock-minus',
      label: t('CONVERSATION.RESOLVE_DROPDOWN.SNOOZE_UNTIL'),
      action: 'snooze',
      value: 'snooze',
    });
    if (resolveActionRef.value.canMarkPending) {
      items.push({
        icon: 'i-lucide-circle-dot-dashed',
        label: t('CONVERSATION.RESOLVE_DROPDOWN.MARK_PENDING'),
        action: 'mark_pending',
        value: 'mark_pending',
      });
    }
  }
  return items;
};

const actionMenuItems = computed(() => {
  const items = props.compact ? compactMenuItems() : [];

  if (can('conversation_update')) {
    items.push(
      currentChat.value.muted
        ? {
            icon: 'i-lucide-volume-1',
            label: t('CONTACT_PANEL.UNMUTE_CONTACT'),
            action: 'unmute',
            value: 'unmute',
          }
        : {
            icon: 'i-lucide-volume-off',
            label: t('CONTACT_PANEL.MUTE_CONTACT'),
            action: 'mute',
            value: 'mute',
          }
    );
  }

  if (can('conversation_export')) {
    items.push({
      icon: 'i-lucide-share',
      label: t('CONTACT_PANEL.SEND_TRANSCRIPT'),
      action: 'send_transcript',
      value: 'send_transcript',
    });
  }

  // PDF record of the conversation (legal audit) and the list of past exports.
  if (
    isModuleOn(FEATURE_FLAGS.CONVERSATION_PDF_EXPORT) &&
    can('conversation_export')
  ) {
    items.push(
      {
        icon: 'i-lucide-file-down',
        label: t('CONVERSATION_EXPORTS.MENU.EXPORT_PDF'),
        action: 'export_pdf',
        value: 'export_pdf',
      },
      {
        icon: 'i-lucide-history',
        label: t('CONVERSATION_EXPORTS.MENU.VIEW_EXPORTS'),
        action: 'view_exports',
        value: 'view_exports',
      }
    );
  }

  // What is left to do here, read by the AI (administrators); the result shows
  // in "Avaliações" of the contact panel (ConversationAiAnalysis).
  // Only when the attendance ended: before that there is nothing left behind yet.
  if (
    isAdmin.value &&
    isModuleOn(FEATURE_FLAGS.AI_AGENTS) &&
    CLOSED_STATUSES.includes(currentChat.value.status)
  ) {
    items.push({
      icon: 'i-lucide-sparkles',
      label: t('CRM_PENDING_ANALYSIS.ANALYZE'),
      action: 'ai_analysis',
      value: 'ai_analysis',
    });
  }

  const { enabled, disabledInConversation, language } = autoTranslate.value;
  if (enabled) {
    items.push({
      icon: 'i-lucide-languages',
      label: disabledInConversation
        ? t('CONVERSATION.HEADER.AUTO_TRANSLATE.TURN_ON')
        : t('CONVERSATION.HEADER.AUTO_TRANSLATE.TURN_OFF'),
      hint: disabledInConversation ? '' : language,
      action: 'auto_translate',
      value: 'auto_translate',
    });
  }

  return items;
});

const toggleAutoTranslate = async () => {
  const disabled = !autoTranslate.value.disabledInConversation;
  try {
    await store.dispatch('setConversationAutoTranslate', {
      conversationId: currentChat.value.id,
      disabled,
    });
    useAlert(
      disabled
        ? t('CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_OFF')
        : t('CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_ON')
    );
  } catch {
    useAlert(t('CONVERSATION.HEADER.AUTO_TRANSLATE.UPDATE_FAILED'));
  }
};

// Also called by the command bar.
const mute = () => {
  // Blocking the contact also resolves the conversation.
  if (refusesStatus(currentChat.value, 'muted')) return;
  store.dispatch('muteConversation', currentChat.value.id);
  useAlert(t('CONTACT_PANEL.MUTED_SUCCESS'));
};

const handleActionClick = ({ action }) => {
  toggleDropdown(false);

  if (action === 'mute') {
    mute();
  } else if (action === 'unmute') {
    store.dispatch('unmuteConversation', currentChat.value.id);
    useAlert(t('CONTACT_PANEL.UNMUTED_SUCCESS'));
  } else if (action === 'send_transcript') {
    toggleEmailModal();
  } else if (action === 'auto_translate') {
    toggleAutoTranslate();
  } else if (action === 'ai_analysis') {
    requestAnalysis(currentChat.value.id);
    updateUISettings({
      is_contact_sidebar_open: true,
      is_copilot_panel_open: false,
      is_conversation_ratings_open: true,
    });
  } else if (action === 'export_pdf') {
    exportDialogRef.value?.open();
  } else if (action === 'view_exports') {
    exportsHistoryRef.value?.open();
  } else if (action === 'contact_panel') {
    updateUISettings({
      is_contact_sidebar_open: !uiSettings.value.is_contact_sidebar_open,
      is_copilot_panel_open: false,
    });
  } else if (action === 'copilot_panel') {
    if (uiSettings.value.is_copilot_panel_open) {
      updateUISettings({
        is_contact_sidebar_open: false,
        is_copilot_panel_open: false,
      });
    } else {
      openCopilot(COPILOT_OPEN_SOURCES.SIDEBAR_TAB);
    }
  } else if (action === 'snooze') {
    resolveActionRef.value?.openSnoozeModal();
  } else if (action === 'mark_pending') {
    resolveActionRef.value?.markPending();
  }
};

// These functions are needed for the event listeners
const unmute = () => {
  store.dispatch('unmuteConversation', currentChat.value.id);
  useAlert(t('CONTACT_PANEL.UNMUTED_SUCCESS'));
};

emitter.on(CMD_MUTE_CONVERSATION, mute);
emitter.on(CMD_UNMUTE_CONVERSATION, unmute);

const openEmailModal = () => toggleEmailModal(true);
emitter.on(CMD_SEND_TRANSCRIPT, openEmailModal);

onUnmounted(() => {
  emitter.off(CMD_MUTE_CONVERSATION, mute);
  emitter.off(CMD_UNMUTE_CONVERSATION, unmute);
  emitter.off(CMD_SEND_TRANSCRIPT, openEmailModal);
});
</script>

<template>
  <div
    class="relative flex items-center actions--container"
    :class="compact ? 'gap-1' : 'gap-2'"
  >
    <ResolveAction
      ref="resolveActionRef"
      :conversation-id="currentChat.id"
      :status="currentChat.status"
      :compact="compact"
    />
    <div
      v-if="actionMenuItems.length"
      v-on-clickaway="() => toggleDropdown(false)"
      class="relative flex items-center group"
    >
      <ButtonV4
        v-tooltip="$t('CONVERSATION.HEADER.MORE_ACTIONS')"
        :aria-label="$t('CONVERSATION.HEADER.MORE_ACTIONS')"
        data-testid="more-actions-button"
        size="sm"
        variant="ghost"
        color="slate"
        icon="i-lucide-more-vertical"
        class="rounded-md group-hover:bg-n-alpha-2"
        @click="toggleDropdown()"
      />
      <DropdownMenu
        v-if="showActionsDropdown"
        :menu-items="actionMenuItems"
        class="mt-1 ltr:right-0 rtl:left-0 top-full"
        :class="compact ? 'max-w-[calc(100vw-1.5rem)]' : ''"
        @action="handleActionClick"
      >
        <template #trailing-icon="{ item }">
          <span
            v-if="item.hint"
            class="flex-shrink-0 ms-auto ps-4 text-sm text-n-slate-11"
          >
            {{ item.hint }}
          </span>
        </template>
      </DropdownMenu>
    </div>
    <EmailTranscriptModal
      v-if="showEmailActionsModal"
      :show="showEmailActionsModal"
      :current-chat="currentChat"
      @cancel="toggleEmailModal"
    />
    <ExportConversationDialog
      ref="exportDialogRef"
      :conversation-id="currentChat.id"
    />
    <ConversationExportsDialog
      ref="exportsHistoryRef"
      :conversation-id="currentChat.id"
      @export="exportDialogRef?.open()"
    />
  </div>
</template>
