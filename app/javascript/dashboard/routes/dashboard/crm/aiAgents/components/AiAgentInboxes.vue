<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import { ROUTES } from '../helpers';

// Where one AI agent or router answers, to read only: it is chosen in the
// settings of each inbox, with the reply limit. An agent may also answer by the
// choice of a router.
defineProps({
  inboxes: { type: Array, required: true },
  routers: { type: Array, default: () => [] },
});

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const inboxRoute = inbox =>
  accountScopedRoute('settings_inbox_show', {
    inboxId: inbox.id,
    tab: 'bot-configuration',
  });
</script>

<template>
  <section
    v-if="inboxes.length || routers.length"
    data-testid="ai-agent-inboxes"
    class="flex flex-wrap items-center text-sm gap-x-3 gap-y-2 text-n-slate-11"
  >
    <span>{{ t('CRM_AI_AGENTS.FORM.ANSWERS_IN') }}</span>
    <router-link
      v-for="inbox in inboxes"
      :key="inbox.id"
      data-testid="ai-agent-inbox"
      :to="inboxRoute(inbox)"
      class="inline-flex items-center max-w-full min-w-0 gap-1.5 font-medium underline text-n-slate-12"
    >
      <ChannelIcon :inbox="inbox" class="shrink-0 size-4" />
      <span class="min-w-0 break-words">{{ inbox.name }}</span>
    </router-link>
    <router-link
      v-for="router in routers"
      :key="`router-${router.id}`"
      data-testid="ai-agent-router"
      :to="accountScopedRoute(ROUTES.ROUTER_EDIT, { routerId: router.id })"
      class="inline-flex items-center max-w-full min-w-0 gap-1.5 font-medium underline text-n-slate-12"
    >
      <Icon icon="i-lucide-split" class="shrink-0 size-4" />
      <span class="min-w-0 break-words">
        {{ t('CRM_AI_AGENTS.FORM.BY_ROUTER', { name: router.name }) }}
      </span>
    </router-link>
  </section>
  <section
    v-else
    data-testid="ai-agent-no-inbox"
    class="flex items-start gap-3 px-4 py-3 text-sm rounded-xl bg-n-blue-3 text-n-slate-12"
  >
    <Icon icon="i-lucide-inbox" class="mt-0.5 size-4 shrink-0" />
    <div class="flex flex-col min-w-0 gap-1">
      <p class="mb-0 font-medium">
        {{ t('CRM_AI_AGENTS.FORM.CHOOSE_INBOX') }}
      </p>
      <p class="mb-0 text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.CHOOSE_INBOX_HELP') }}
      </p>
      <router-link
        :to="accountScopedRoute('settings_inbox_list')"
        class="font-medium underline text-n-slate-12"
      >
        {{ t('CRM_AI_AGENTS.FORM.OPEN_INBOXES') }}
      </router-link>
    </div>
  </section>
</template>
