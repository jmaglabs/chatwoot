<script setup>
import { ref, computed } from 'vue';
import { useAlert } from 'dashboard/composables';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { useToggle } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useStore, useStoreGetters } from 'dashboard/composables/store';
import { useEmitter } from 'dashboard/composables/emitter';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { useFunctionKeys } from 'dashboard/composables/useFunctionKeys';
import { usePendingRule } from 'dashboard/composables/usePendingRule';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';

import WootDropdownItem from 'shared/components/ui/dropdown/DropdownItem.vue';
import WootDropdownMenu from 'shared/components/ui/dropdown/DropdownMenu.vue';
import wootConstants from 'dashboard/constants/globals';
import {
  CMD_REOPEN_CONVERSATION,
  CMD_RESOLVE_CONVERSATION,
} from 'dashboard/helper/commandbar/events';

import ButtonGroup from 'dashboard/components-next/buttonGroup/ButtonGroup.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ConversationResolveAttributesModal from 'dashboard/components-next/ConversationWorkflow/ConversationResolveAttributesModal.vue';
import { useCommandBar } from '@chatwoot/jumpbar';
import { SNOOZE_CONVERSATION_PAGE } from 'dashboard/modules/command-bar/commands';

// Phone header: one icon button (resolve, reopen or open). Snooze and "mark as
// pending" move to the "⋮" menu, which calls them through defineExpose.
defineProps({
  compact: { type: Boolean, default: false },
});

const store = useStore();
const getters = useStoreGetters();
const { t } = useI18n();
const commandBar = useCommandBar();
const { can } = usePolicy();
const canUpdate = computed(() => can('conversation_update'));
const { checkMissingAttributes } = useConversationRequiredAttributes();
const { isPendingRuleActive } = usePendingRule();
const { refusesStatus } = useAttendanceWindows();

const arrowDownButtonRef = ref(null);
const isLoading = ref(false);
const resolveAttributesModalRef = ref(null);

const [showActionsDropdown, toggleDropdown] = useToggle();
const closeDropdown = () => toggleDropdown(false);
const openDropdown = () => toggleDropdown(true);

const currentChat = computed(() => getters.getSelectedChat.value);

const isOpen = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.OPEN
);
const isPending = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.PENDING
);
const isResolved = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.RESOLVED
);
const isSnoozed = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.SNOOZED
);

const showAdditionalActions = computed(
  () => canUpdate.value && !isPending.value && !isSnoozed.value
);

// Under "Conversa nova nasce pendente" it never goes back to pending.
const canMarkPending = computed(
  () => !isPending.value && !isPendingRuleActive.value
);

const showOpenButton = computed(() => {
  return isPending.value || isSnoozed.value;
});

const getConversationParams = () => {
  const allConversations = document.querySelectorAll(
    '.conversations-list .conversation'
  );

  const activeConversation = document.querySelector(
    'div.conversations-list div.conversation.active'
  );
  const activeConversationIndex = [...allConversations].indexOf(
    activeConversation
  );
  const lastConversationIndex = allConversations.length - 1;

  return {
    all: allConversations,
    activeIndex: activeConversationIndex,
    lastIndex: lastConversationIndex,
  };
};

const openSnoozeModal = () => {
  if (refusesStatus(currentChat.value, wootConstants.STATUS_TYPE.SNOOZED))
    return;
  commandBar.open({ page: SNOOZE_CONVERSATION_PAGE });
};

const toggleStatus = (status, snoozedUntil, customAttributes = null) => {
  closeDropdown();
  isLoading.value = true;

  const payload = {
    conversationId: currentChat.value.id,
    status,
    snoozedUntil,
  };

  if (customAttributes) {
    payload.customAttributes = customAttributes;
  }

  store.dispatch('toggleStatus', payload).then(failure => {
    useAlert(
      failure
        ? failure.error || t('CONVERSATION.CHANGE_STATUS_FAILED')
        : t('CONVERSATION.CHANGE_STATUS')
    );
    isLoading.value = false;
  });
};

const handleResolveWithAttributes = ({ attributes, context }) => {
  if (context) {
    const currentCustomAttributes = currentChat.value.custom_attributes || {};
    const mergedAttributes = { ...currentCustomAttributes, ...attributes };
    toggleStatus(
      wootConstants.STATUS_TYPE.RESOLVED,
      context.snoozedUntil,
      mergedAttributes
    );
  }
};

const onCmdOpenConversation = () => {
  if (!canUpdate.value || refusesStatus(currentChat.value)) return;
  toggleStatus(wootConstants.STATUS_TYPE.OPEN);
};

const onCmdResolveConversation = () => {
  if (!canUpdate.value || refusesStatus(currentChat.value)) return;
  const currentCustomAttributes = currentChat.value.custom_attributes || {};
  const { hasMissing, missing } = checkMissingAttributes(
    currentCustomAttributes
  );

  if (hasMissing) {
    const conversationContext = {
      id: currentChat.value.id,
      snoozedUntil: null,
    };
    resolveAttributesModalRef.value?.open(
      missing,
      currentCustomAttributes,
      conversationContext
    );
  } else {
    toggleStatus(wootConstants.STATUS_TYPE.RESOLVED);
  }
};

const keyboardEvents = {
  'Alt+KeyM': {
    action: () => arrowDownButtonRef.value?.$el.click(),
    allowOnFocusedInput: true,
  },
  '$mod+Alt+KeyE': {
    action: async event => {
      if (!canUpdate.value) return;
      event.preventDefault();
      if (refusesStatus(currentChat.value)) return;
      const { all, activeIndex, lastIndex } = getConversationParams();
      onCmdResolveConversation();

      if (activeIndex < lastIndex) {
        all[activeIndex + 1].click();
      } else if (all.length > 1) {
        all[0].click();
        document.querySelector('.conversations-list').scrollTop = 0;
      }
    },
  },
};

useKeyboardEvents(keyboardEvents);

// F4: resolve an open conversation; reopen a resolved, pending or snoozed one.
useFunctionKeys({
  F4: () => {
    if (isLoading.value) return;
    if (isOpen.value) onCmdResolveConversation();
    else onCmdOpenConversation();
  },
});
useEmitter(CMD_REOPEN_CONVERSATION, onCmdOpenConversation);
useEmitter(CMD_RESOLVE_CONVERSATION, onCmdResolveConversation);

const markPending = () => {
  if (refusesStatus(currentChat.value, wootConstants.STATUS_TYPE.PENDING))
    return;
  toggleStatus(wootConstants.STATUS_TYPE.PENDING);
};

defineExpose({
  showAdditionalActions,
  canMarkPending,
  openSnoozeModal,
  markPending,
});
</script>

<template>
  <div
    v-if="canUpdate"
    class="flex relative justify-end items-center resolve-actions"
  >
    <template v-if="compact">
      <Button
        v-if="isOpen"
        v-tooltip.bottom="t('CONVERSATION.HEADER.RESOLVE_ACTION')"
        :aria-label="t('CONVERSATION.HEADER.RESOLVE_ACTION')"
        icon="i-lucide-check-check"
        size="sm"
        color="slate"
        variant="ghost"
        data-testid="resolve-action-compact"
        :is-loading="isLoading"
        @click="onCmdResolveConversation"
      />
      <Button
        v-else-if="isResolved"
        v-tooltip.bottom="t('CONVERSATION.HEADER.REOPEN_ACTION')"
        :aria-label="t('CONVERSATION.HEADER.REOPEN_ACTION')"
        icon="i-lucide-rotate-ccw"
        size="sm"
        color="slate"
        variant="ghost"
        data-testid="resolve-action-compact"
        :is-loading="isLoading"
        @click="onCmdOpenConversation"
      />
      <Button
        v-else-if="showOpenButton"
        v-tooltip.bottom="t('CONVERSATION.HEADER.OPEN_ACTION')"
        :aria-label="t('CONVERSATION.HEADER.OPEN_ACTION')"
        icon="i-lucide-inbox"
        size="sm"
        color="slate"
        variant="ghost"
        data-testid="resolve-action-compact"
        :is-loading="isLoading"
        @click="onCmdOpenConversation"
      />
    </template>
    <ButtonGroup
      v-else
      class="flex-shrink-0 rounded-lg shadow outline-1 outline"
      :class="!showOpenButton ? 'outline-n-container' : 'outline-transparent'"
    >
      <Button
        v-if="isOpen"
        :label="t('CONVERSATION.HEADER.RESOLVE_ACTION')"
        size="sm"
        color="slate"
        no-animation
        class="ltr:rounded-r-none rtl:rounded-l-none !outline-0"
        :is-loading="isLoading"
        @click="onCmdResolveConversation"
      />
      <Button
        v-else-if="isResolved"
        :label="t('CONVERSATION.HEADER.REOPEN_ACTION')"
        size="sm"
        color="slate"
        no-animation
        class="ltr:rounded-r-none rtl:rounded-l-none !outline-0"
        :is-loading="isLoading"
        @click="onCmdOpenConversation"
      />
      <Button
        v-else-if="showOpenButton"
        :label="t('CONVERSATION.HEADER.OPEN_ACTION')"
        size="sm"
        color="slate"
        no-animation
        :is-loading="isLoading"
        @click="onCmdOpenConversation"
      />
      <Button
        v-if="showAdditionalActions"
        ref="arrowDownButtonRef"
        icon="i-lucide-chevron-down"
        :disabled="isLoading"
        size="sm"
        no-animation
        class="ltr:rounded-l-none rtl:rounded-r-none !outline-0"
        color="slate"
        trailing-icon
        @click="openDropdown"
      />
    </ButtonGroup>
    <div
      v-if="showActionsDropdown"
      v-on-clickaway="closeDropdown"
      class="border rounded-lg shadow-lg border-n-strong dark:border-n-strong box-content p-2 w-fit z-10 bg-n-alpha-3 backdrop-blur-[100px] absolute block left-auto top-full mt-0.5 start-0 xl:start-auto xl:end-0 max-w-[12.5rem] min-w-[9.75rem] [&_ul>li]:mb-0"
    >
      <WootDropdownMenu class="mb-0">
        <WootDropdownItem v-if="!isPending">
          <Button
            :label="t('CONVERSATION.RESOLVE_DROPDOWN.SNOOZE_UNTIL')"
            ghost
            slate
            sm
            start
            icon="i-lucide-alarm-clock-minus"
            class="w-full"
            @click="() => openSnoozeModal()"
          />
        </WootDropdownItem>
        <WootDropdownItem v-if="canMarkPending">
          <Button
            :label="t('CONVERSATION.RESOLVE_DROPDOWN.MARK_PENDING')"
            ghost
            slate
            sm
            start
            icon="i-lucide-circle-dot-dashed"
            class="w-full"
            @click="markPending"
          />
        </WootDropdownItem>
      </WootDropdownMenu>
    </div>
    <ConversationResolveAttributesModal
      ref="resolveAttributesModalRef"
      @submit="handleResolveWithAttributes"
    />
  </div>
</template>
