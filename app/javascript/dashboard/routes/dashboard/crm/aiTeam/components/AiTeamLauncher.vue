<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { onKeyStroke } from '@vueuse/core';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { useRouteAccess } from 'dashboard/components-next/sidebar/provider';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Button from 'dashboard/components-next/button/Button.vue';
import AiTeamChat from './AiTeamChat.vue';
import { AI_TEAM_ROUTE_NAMES, CONVERSATION_ROUTES, ROUTES } from '../helpers';

// The Equipe de IA on every screen: a round button at the bottom right that
// opens the chat in a side panel. On conversation and mailbox screens the
// reply box sits at the bottom, so the button becomes a small tab on the right
// edge there. Hidden on the Equipe de IA screens themselves and for who may
// not open the Central (role or module).
const { t } = useI18n();
const route = useRoute();
const { accountId, accountScopedRoute } = useAccount();
const { isAllowed } = useRouteAccess();
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const isOpen = ref(false);
// The chat of the panel; a new one each time the person starts over.
const threadId = ref(null);

const centralRoute = computed(() => accountScopedRoute(ROUTES.CENTRAL));
const isVisible = computed(
  () =>
    Boolean(accountId.value) &&
    !AI_TEAM_ROUTE_NAMES.includes(route.name) &&
    isAllowed(centralRoute.value)
);
const isOnConversation = computed(() =>
  CONVERSATION_ROUTES.includes(route.name)
);
// The Captain copilot button also sits at the bottom right.
const hasCopilot = computed(() =>
  isFeatureEnabledonAccount.value(accountId.value, FEATURE_FLAGS.CAPTAIN)
);
const centralLink = computed(() =>
  threadId.value
    ? { ...centralRoute.value, query: { conversa: String(threadId.value) } }
    : centralRoute.value
);

const close = () => {
  isOpen.value = false;
};
const onThread = thread => {
  threadId.value = thread.id;
};

onKeyStroke('Escape', () => {
  if (isOpen.value) close();
});
watch(isVisible, visible => {
  if (!visible) close();
});
watch(accountId, () => {
  threadId.value = null;
  close();
});
</script>

<template>
  <template v-if="isVisible">
    <button
      v-if="!isOpen && isOnConversation"
      type="button"
      class="fixed z-30 flex items-center justify-center w-7 h-12 -translate-y-1/2 border border-e-0 shadow top-1/2 ltr:right-0 rtl:left-0 ltr:rounded-l-lg rtl:rounded-r-lg border-n-weak bg-n-solid-2 text-n-blue-11 hover:w-8 transition-[width]"
      :aria-label="t('CRM_AI_TEAM.LAUNCHER.OPEN')"
      :title="t('CRM_AI_TEAM.LAUNCHER.OPEN')"
      data-testid="ai-team-launcher"
      @click="isOpen = true"
    >
      <span class="i-lucide-sparkles size-4" aria-hidden="true" />
    </button>
    <button
      v-else-if="!isOpen"
      type="button"
      class="fixed z-30 flex items-center justify-center rounded-full shadow-md ltr:right-4 rtl:left-4 size-11 bg-n-brand text-white hover:brightness-110"
      :class="hasCopilot ? 'bottom-20' : 'bottom-4'"
      :aria-label="t('CRM_AI_TEAM.LAUNCHER.OPEN')"
      :title="t('CRM_AI_TEAM.LAUNCHER.OPEN')"
      data-testid="ai-team-launcher"
      @click="isOpen = true"
    >
      <span class="i-lucide-sparkles size-5" aria-hidden="true" />
    </button>
    <div
      v-if="isOpen"
      class="fixed inset-0 z-40 bg-n-alpha-black1 md:bg-transparent"
      data-testid="ai-team-backdrop"
      @click="close"
    />
    <aside
      v-if="isOpen"
      role="dialog"
      :aria-label="t('CRM_AI_TEAM.TITLE')"
      class="fixed inset-y-0 z-50 flex flex-col ltr:right-0 rtl:left-0 w-[min(26rem,100vw)] border-s border-n-weak bg-n-solid-1 shadow-xl"
      data-testid="ai-team-panel"
    >
      <header
        class="flex items-center min-w-0 gap-2 px-3 py-2 border-b border-n-weak"
      >
        <span class="i-lucide-sparkles size-4 text-n-blue-11 shrink-0" />
        <h2 class="flex-1 min-w-0 m-0 text-sm font-medium break-words">
          {{ t('CRM_AI_TEAM.TITLE') }}
        </h2>
        <RouterLink
          :to="centralLink"
          class="text-xs text-end text-n-blue-11 hover:underline min-w-0 break-words"
          data-testid="ai-team-open-central"
          @click="close"
        >
          {{ t('CRM_AI_TEAM.LAUNCHER.OPEN_CENTRAL') }}
        </RouterLink>
        <Button
          icon="i-lucide-plus"
          size="xs"
          variant="ghost"
          color="slate"
          :aria-label="t('CRM_AI_TEAM.NEW_CHAT')"
          :title="t('CRM_AI_TEAM.NEW_CHAT')"
          @click="threadId = null"
        />
        <Button
          icon="i-lucide-x"
          size="xs"
          variant="ghost"
          color="slate"
          :aria-label="t('CRM_AI_TEAM.LAUNCHER.CLOSE')"
          :title="t('CRM_AI_TEAM.LAUNCHER.CLOSE')"
          data-testid="ai-team-close"
          @click="close"
        />
      </header>
      <AiTeamChat
        class="flex-1"
        compact
        :thread-id="threadId"
        @thread="onThread"
      />
    </aside>
  </template>
</template>
