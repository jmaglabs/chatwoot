<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { onClickOutside } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAgentsList } from 'dashboard/composables/useAgentsList';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import {
  coAssigneesOf,
  isAnsweredBy,
  isReplyRuleOn,
} from 'dashboard/helper/replyRule';
import ContactDetailsItem from './ContactDetailsItem.vue';
import MultiselectDropdownItems from 'shared/components/ui/MultiselectDropdownItems.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Avatar from 'next/avatar/Avatar.vue';

// "Também atendem": the people who answer the customer next to the
// assigned agent. They have the same rights as the assignee (reply,
// transfer, change this list); an administrator can always change it.
const store = useStore();
const { t } = useI18n();
const { can } = usePolicy();
const { isAdmin } = useAdmin();
const currentChat = useMapGetter('getSelectedChat');
const currentUser = useMapGetter('getCurrentUser');
const currentAccountId = useMapGetter('getCurrentAccountId');
const getAccount = useMapGetter('accounts/getAccount');
const { agentsList } = useAgentsList(false);

const assignee = computed(() => {
  const person = currentChat.value?.meta?.assignee;
  if (!person || isAIAssigneeType(currentChat.value?.meta?.assignee_type)) {
    return null;
  }
  return person;
});

const coAssignees = computed(() => coAssigneesOf(currentChat.value));

const options = computed(() =>
  agentsList.value.filter(
    agent =>
      agent.id &&
      !isAIAssigneeType(agent.assignee_type) &&
      agent.id !== assignee.value?.id
  )
);

const canEdit = computed(() => {
  if (!can('conversation_assign')) return false;
  const settings = getAccount.value(currentAccountId.value)?.settings;
  if (!isReplyRuleOn(settings) || isAdmin.value) return true;
  return isAnsweredBy(currentChat.value, currentUser.value?.id);
});

const isOpen = ref(false);
const isSaving = ref(false);
const close = () => {
  isOpen.value = false;
};
const boxRef = ref(null);
onClickOutside(boxRef, close);

const onToggle = async person => {
  if (isSaving.value) return;
  const ids = coAssignees.value.map(item => item.id);
  const userIds = ids.includes(person.id)
    ? ids.filter(id => id !== person.id)
    : [...ids, person.id];
  isSaving.value = true;
  try {
    await store.dispatch('updateCoAssignees', {
      conversationId: currentChat.value.id,
      userIds,
    });
    useAlert(t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.SAVED'));
  } catch (error) {
    useAlert(
      error?.response?.data?.error ||
        t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.FAILED')
    );
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <div v-if="assignee" data-testid="co-assignees">
    <ContactDetailsItem
      compact
      :title="$t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.LABEL')"
    >
      <template #button>
        <NextButton
          v-if="canEdit"
          link
          xs
          :icon="coAssignees.length ? 'i-lucide-pencil' : 'i-lucide-plus'"
          class="!gap-1"
          data-testid="co-assignees-edit"
          :label="
            coAssignees.length
              ? $t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.EDIT')
              : $t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.ADD')
          "
          @click="isOpen = !isOpen"
        />
      </template>
    </ContactDetailsItem>
    <div ref="boxRef" class="relative w-full mb-2" @keyup.esc="close">
      <ul
        v-if="coAssignees.length"
        class="flex flex-wrap gap-1.5 m-0 list-none"
      >
        <li
          v-for="person in coAssignees"
          :key="person.id"
          data-testid="co-assignees-person"
          class="flex items-center min-w-0 max-w-full gap-1.5 px-1.5 py-1 rounded-lg bg-n-alpha-2"
        >
          <Avatar
            :src="person.thumbnail || person.avatar_url"
            :name="person.name"
            :size="16"
            rounded-full
          />
          <span class="min-w-0 text-sm break-words text-n-slate-12">
            {{ person.name }}
          </span>
        </li>
      </ul>
      <p v-else class="m-0 text-sm break-words text-n-slate-11">
        {{ $t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.EMPTY') }}
      </p>
      <div
        v-if="isOpen"
        class="box-border mt-2 w-full border rounded-lg bg-n-alpha-3 backdrop-blur-[100px] absolute shadow-lg border-n-strong p-2 z-[9999]"
      >
        <div class="flex items-start justify-between gap-2 mb-1">
          <h4 class="m-0 text-sm break-words text-n-slate-11">
            {{ $t('CONVERSATION_SIDEBAR.CO_ASSIGNEES.HINT') }}
          </h4>
          <NextButton ghost slate xs icon="i-lucide-x" @click="close" />
        </div>
        <MultiselectDropdownItems
          :options="options"
          :selected-items="coAssignees"
          wrap-names
          :input-placeholder="
            $t('AGENT_MGMT.MULTI_SELECTOR.SEARCH.PLACEHOLDER.AGENT')
          "
          :no-search-result="
            $t('AGENT_MGMT.MULTI_SELECTOR.SEARCH.NO_RESULTS.AGENT')
          "
          @select="onToggle"
        />
      </div>
    </div>
  </div>
</template>
