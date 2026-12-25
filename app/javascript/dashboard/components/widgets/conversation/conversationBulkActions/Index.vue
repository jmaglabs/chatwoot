<script setup>
import { ref, computed, onMounted, onUnmounted, useAttrs } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store.js';
import { getUnixTime } from 'date-fns';
import { findSnoozeTime } from 'dashboard/helper/snoozeHelpers';
import { emitter } from 'shared/helpers/mitt';
import { useBulkActions } from 'dashboard/composables/chatlist/useBulkActions.js';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import wootConstants from 'dashboard/constants/globals';
import {
  CMD_BULK_ACTION_SNOOZE_CONVERSATION,
  CMD_BULK_ACTION_REOPEN_CONVERSATION,
  CMD_BULK_ACTION_RESOLVE_CONVERSATION,
} from 'dashboard/helper/commandbar/events';

import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import BulkAgentActions from './BulkAgentActions.vue';
import BulkUpdateActions from './BulkUpdateActions.vue';
import BulkLabelActions from './BulkLabelActions.vue';
import BulkTeamActions from './BulkTeamActions.vue';
import BulkMacroActions from './BulkMacroActions.vue';
import CustomSnoozeModal from 'dashboard/components/CustomSnoozeModal.vue';
import PendingAnalysisDialog from 'dashboard/routes/dashboard/crm/attendance/PendingAnalysisDialog.vue';

const props = defineProps({
  conversations: {
    type: Array,
    default: () => [],
  },
  allConversationsSelected: {
    type: Boolean,
    default: false,
  },
  selectedInboxes: {
    type: Array,
    default: () => [],
  },
  showOpenAction: {
    type: Boolean,
    default: false,
  },
  showResolvedAction: {
    type: Boolean,
    default: false,
  },
  showSnoozedAction: {
    type: Boolean,
    default: false,
  },
  // "Selecionar todas", Gmail style: how many are loaded and how many the list has.
  visibleCount: {
    type: Number,
    default: 0,
  },
  // Selected conversations that are not loaded in the list.
  offScreenCount: {
    type: Number,
    default: 0,
  },
  listTotal: {
    type: Number,
    default: 0,
  },
  // Tab, inbox, folder or status name; empty for any other filter ("deste filtro").
  listName: {
    type: String,
    default: '',
  },
  canSelectWholeList: {
    type: Boolean,
    default: false,
  },
  isSelectingWholeList: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['selectAllConversations', 'selectWholeList']);

// From this many conversations on, a status or label change asks first.
const CONFIRM_FROM = 25;

defineOptions({
  inheritAttrs: false,
});

const attrs = useAttrs();
const { t } = useI18n();

const {
  onAssignAgent,
  onAssignLabels,
  onRemoveLabels,
  onAssignTeamsForBulk: onAssignTeam,
  onUpdateConversations,
  onExecuteMacro,
} = useBulkActions();

const { can, isFeatureFlagEnabled } = usePolicy();
const isMacrosEnabled = computed(() =>
  isFeatureFlagEnabled(FEATURE_FLAGS.MACROS)
);
const currentRole = useMapGetter('getCurrentRole');
const isAdmin = computed(() => currentRole.value === 'administrator');
const { isModuleOn } = useAccountModules();

// "Analisar com IA" (administrators): what is left to do in the selected ones.
// The dialog shows how many and the cost before a yes; nothing is sent to the
// customers and the conversations stay as they are.
const canAnalyze = computed(
  () => isAdmin.value && isModuleOn(FEATURE_FLAGS.AI_AGENTS)
);
const analysisDialogRef = ref(null);
const openAnalysis = () =>
  analysisDialogRef.value?.open({ ids: props.conversations });

const allConversationsInStore = useMapGetter('getAllConversations');
const selectedIdSet = useMapGetter('bulkActions/getSelectedConversationIdSet');
const wholeList = useMapGetter('bulkActions/getWholeList');
const progress = useMapGetter('bulkActions/getProgress');

// Only the loaded conversations have their labels here; one pass over them, not one per selected id.
const appliedLabelsForSelection = computed(() => {
  const applied = new Set();
  (allConversationsInStore.value || []).forEach(conversation => {
    if (!selectedIdSet.value.has(conversation.id)) return;
    (conversation.labels || []).forEach(label => applied.add(label));
  });
  return Array.from(applied);
});

const selectedCount = computed(() => props.conversations.length);

const selectedLabel = computed(() => {
  if (progress.value) {
    return t('BULK_ACTION.PROGRESS', progress.value);
  }
  return t(
    'BULK_ACTION.CONVERSATIONS_SELECTED',
    { n: selectedCount.value, conversationCount: selectedCount.value },
    selectedCount.value
  );
});

// Gmail style, inside the bar: "Selecionar todas" marks the loaded ones, then a
// link selects the whole list.
const selectionNotice = computed(() => {
  const list = props.listName
    ? t('BULK_ACTION.SELECT_ALL.IN_LIST', { name: props.listName })
    : t('BULK_ACTION.SELECT_ALL.IN_FILTER');
  if (wholeList.value) {
    const { count, truncated, limit } = wholeList.value;
    if (truncated) {
      return {
        text: t('BULK_ACTION.SELECT_ALL.TRUNCATED', { limit, count, list }),
      };
    }
    return {
      text: t(
        'BULK_ACTION.SELECT_ALL.WHOLE_LIST_SELECTED',
        { n: count, list },
        count
      ),
    };
  }
  if (!props.allConversationsSelected) {
    return { selectVisible: t('BULK_ACTION.SELECT_ALL.LABEL') };
  }
  if (!props.canSelectWholeList) return null;
  const visible = props.visibleCount;
  let link = t('BULK_ACTION.SELECT_ALL.SELECT_WHOLE_LIST_NO_COUNT', { list });
  if (props.isSelectingWholeList) {
    link = t('BULK_ACTION.SELECT_ALL.LOADING');
  } else if (props.listTotal > visible) {
    link = t('BULK_ACTION.SELECT_ALL.SELECT_WHOLE_LIST', {
      count: props.listTotal,
      list,
    });
  }
  return {
    text: t('BULK_ACTION.SELECT_ALL.VISIBLE_SELECTED', { n: visible }, visible),
    link,
  };
});

const isBusy = computed(() => Boolean(progress.value));

// A big change shows the number of conversations and waits for a yes.
const confirmDialogRef = ref(null);
const pendingAction = ref(null);

const needsConfirmation = computed(
  () => Boolean(wholeList.value) || selectedCount.value >= CONFIRM_FROM
);

const confirmTitle = computed(() =>
  t('BULK_ACTION.CONFIRM.TITLE', { n: selectedCount.value })
);
const confirmDescription = computed(() =>
  t(
    props.offScreenCount > 0
      ? 'BULK_ACTION.CONFIRM.DESCRIPTION_OFF_SCREEN'
      : 'BULK_ACTION.CONFIRM.DESCRIPTION',
    {
      n: selectedCount.value,
      action: pendingAction.value?.name || '',
    }
  )
);
const confirmLabel = computed(() =>
  t('BULK_ACTION.CONFIRM.CONFIRM', { n: selectedCount.value })
);

function confirmFirst(name, run) {
  if (!needsConfirmation.value) {
    run();
    return;
  }
  pendingAction.value = { name, run };
  confirmDialogRef.value?.open();
}

function onConfirmAction() {
  const action = pendingAction.value;
  pendingAction.value = null;
  confirmDialogRef.value?.close();
  action?.run();
}

const STATUS_ACTION_NAMES = {
  resolved: 'CONVERSATION.HEADER.RESOLVE_ACTION',
  open: 'CONVERSATION.HEADER.REOPEN_ACTION',
  snoozed: 'BULK_ACTION.UPDATE.SNOOZE_UNTIL',
};

function updateConversations(status, snoozedUntil) {
  confirmFirst(
    t(STATUS_ACTION_NAMES[status] || 'BULK_ACTION.UPDATE.CHANGE_STATUS'),
    () => onUpdateConversations(status, snoozedUntil)
  );
}

function assignLabels(labels) {
  confirmFirst(
    `${t('BULK_ACTION.LABELS.ASSIGN_LABELS')}: ${labels.join(', ')}`,
    () => onAssignLabels(labels)
  );
}

function removeLabels(labels) {
  confirmFirst(
    `${t('BULK_ACTION.LABELS.REMOVE_LABELS')}: ${labels.join(', ')}`,
    () => onRemoveLabels(labels)
  );
}

const showCustomTimeSnoozeModal = ref(false);

function onCmdSnoozeConversation(snoozeType) {
  if (snoozeType === wootConstants.SNOOZE_OPTIONS.UNTIL_CUSTOM_TIME) {
    showCustomTimeSnoozeModal.value = true;
  } else if (typeof snoozeType === 'number') {
    updateConversations('snoozed', snoozeType);
  } else {
    updateConversations('snoozed', findSnoozeTime(snoozeType) || null);
  }
}

function onCmdReopenConversation() {
  updateConversations('open', null);
}

function onCmdResolveConversation() {
  updateConversations('resolved', null);
}

function customSnoozeTime(customSnoozedTime) {
  showCustomTimeSnoozeModal.value = false;
  if (customSnoozedTime) {
    updateConversations('snoozed', getUnixTime(customSnoozedTime));
  }
}

function hideCustomSnoozeModal() {
  showCustomTimeSnoozeModal.value = false;
}

// Computed property with getter/setter to enable v-model usage
const allSelected = computed({
  get: () => props.allConversationsSelected,
  set: value => {
    emit('selectAllConversations', value);
  },
});

onMounted(() => {
  emitter.on(CMD_BULK_ACTION_SNOOZE_CONVERSATION, onCmdSnoozeConversation);
  emitter.on(CMD_BULK_ACTION_REOPEN_CONVERSATION, onCmdReopenConversation);
  emitter.on(CMD_BULK_ACTION_RESOLVE_CONVERSATION, onCmdResolveConversation);
});

onUnmounted(() => {
  emitter.off(CMD_BULK_ACTION_SNOOZE_CONVERSATION, onCmdSnoozeConversation);
  emitter.off(CMD_BULK_ACTION_REOPEN_CONVERSATION, onCmdReopenConversation);
  emitter.off(CMD_BULK_ACTION_RESOLVE_CONVERSATION, onCmdResolveConversation);
});
</script>

<template>
  <Transition
    enter-active-class="transition-all duration-200 ease-out origin-bottom"
    enter-from-class="opacity-0 scale-95 translate-y-2"
    enter-to-class="opacity-100 scale-100 translate-y-0"
    leave-active-class="transition-all duration-150 ease-in origin-bottom"
    leave-from-class="opacity-100 scale-100 translate-y-0"
    leave-to-class="opacity-0 scale-95 translate-y-2"
  >
    <div
      v-if="conversations.length > 0"
      v-bind="attrs"
      class="px-2 absolute bottom-20 sm:bottom-4 left-1/2 -translate-x-1/2 z-30 w-full origin-bottom"
      data-testid="bulk-action-bar"
    >
      <div
        class="flex flex-col gap-1.5 p-2 bg-n-button-color outline outline-1 -outline-offset-1 rounded-[10px] outline-n-weak shadow-[0_0_12px_0_rgba(27,40,59,0.08)]"
      >
        <div class="ms-0.5 flex items-center justify-between gap-2 min-w-0">
          <label class="cursor-pointer flex items-center gap-1.5 min-w-0">
            <Checkbox
              v-model="allSelected"
              :indeterminate="!allConversationsSelected"
              :label="$t('BULK_ACTION.SELECT_ALL.TOOLTIP')"
              :disabled="isBusy"
              class="flex-shrink-0"
            />
            <span
              class="cursor-pointer text-sm font-medium text-n-slate-12 break-words"
              data-testid="bulk-selected-label"
              aria-live="polite"
            >
              {{ selectedLabel }}
            </span>
          </label>
          <NextButton
            :label="$t('BULK_ACTION.CLEAR_SELECTION')"
            ghost
            class="!text-n-blue-11 !px-1 !h-6 flex-shrink-0"
            sm
            :disabled="isBusy"
            @click="allSelected = false"
          />
        </div>
        <div
          v-if="selectionNotice"
          class="ms-0.5 text-xs text-n-slate-11 break-words"
          data-testid="bulk-selection-notice"
        >
          <button
            v-if="selectionNotice.selectVisible"
            v-tooltip.top="$t('BULK_ACTION.SELECT_ALL.TOOLTIP')"
            type="button"
            class="p-0 font-medium text-n-blue-11 hover:underline disabled:opacity-60 text-start"
            :disabled="isBusy"
            data-testid="bulk-select-visible"
            @click="allSelected = true"
          >
            {{ selectionNotice.selectVisible }}
          </button>
          <template v-else>
            <span class="block">{{ selectionNotice.text }}</span>
            <button
              v-if="selectionNotice.link"
              type="button"
              class="block p-0 mt-0.5 font-medium underline text-n-blue-11 disabled:opacity-60 disabled:cursor-wait text-start"
              :disabled="isSelectingWholeList || isBusy"
              data-testid="bulk-select-whole-list"
              @click="emit('selectWholeList')"
            >
              {{ selectionNotice.link }}
            </button>
          </template>
        </div>
        <div
          class="flex flex-wrap items-center justify-end gap-1 border-t border-n-weak pt-1.5"
          :class="{ 'opacity-50 pointer-events-none': isBusy }"
        >
          <BulkLabelActions
            v-if="can('conversation_update')"
            @assign="assignLabels"
          />
          <BulkLabelActions
            v-if="can('conversation_update')"
            action="remove"
            :applied-labels="appliedLabelsForSelection"
            @remove="removeLabels"
          />
          <BulkUpdateActions
            v-if="can('conversation_update')"
            :show-resolve="!showResolvedAction"
            :show-reopen="!showOpenAction"
            :show-snooze="!showSnoozedAction"
            @update="updateConversations"
          />
          <BulkAgentActions
            v-if="can('conversation_assign')"
            :selected-inboxes="selectedInboxes"
            :conversation-count="conversations.length"
            @select="onAssignAgent"
          />
          <BulkTeamActions
            v-if="can('conversation_assign')"
            :conversation-count="conversations.length"
            @select="onAssignTeam"
          />
          <BulkMacroActions
            v-if="isMacrosEnabled"
            :conversation-count="conversations.length"
            @execute="onExecuteMacro"
          />
          <NextButton
            v-if="canAnalyze"
            v-tooltip="$t('CRM_PENDING_ANALYSIS.ANALYZE')"
            :aria-label="$t('CRM_PENDING_ANALYSIS.ANALYZE')"
            data-testid="bulk-ai-analysis"
            icon="i-lucide-sparkles"
            slate
            xs
            ghost
            @click="openAnalysis"
          />
        </div>
      </div>
    </div>
  </Transition>
  <woot-modal
    v-model:show="showCustomTimeSnoozeModal"
    :on-close="hideCustomSnoozeModal"
  >
    <CustomSnoozeModal
      @close="hideCustomSnoozeModal"
      @choose-time="customSnoozeTime"
    />
  </woot-modal>
  <PendingAnalysisDialog v-if="canAnalyze" ref="analysisDialogRef" />
  <Dialog
    ref="confirmDialogRef"
    type="alert"
    :title="confirmTitle"
    :description="confirmDescription"
    :confirm-button-label="confirmLabel"
    @confirm="onConfirmAction"
    @close="pendingAction = null"
  />
</template>
