<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import { ROUTES, apiErrorMessage, channelName } from '../helpers';

// AI agents of the account and the conversations they passed to people.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const agents = ref([]);
const handoffs = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const confirmingId = ref(null);
const busyId = ref(null);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [agentsResponse, handoffsResponse] = await Promise.all([
      CrmAiAgentsAPI.get(),
      CrmAiAgentsAPI.getHandoffs(),
    ]);
    agents.value = agentsResponse.data.payload || [];
    handoffs.value = handoffsResponse.data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openAgent = agent =>
  router.push(accountScopedRoute(ROUTES.EDIT, { agentId: agent.id }));

const removeAgent = async agent => {
  busyId.value = agent.id;
  try {
    await CrmAiAgentsAPI.delete(agent.id);
    agents.value = agents.value.filter(item => item.id !== agent.id);
    useAlert(t('CRM_AI_AGENTS.LIST.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
    confirmingId.value = null;
  }
};

const giveBack = async handoff => {
  busyId.value = `handoff-${handoff.id}`;
  try {
    await CrmAiAgentsAPI.resolveHandoff(handoff.id);
    handoffs.value = handoffs.value.filter(item => item.id !== handoff.id);
    useAlert(t('CRM_AI_AGENTS.HANDOFFS.GIVEN_BACK'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
  }
};

const inboxesText = agent =>
  agent.inboxes?.length
    ? agent.inboxes
        .map(inbox => `${inbox.name} (${channelName(inbox.channel_type)})`)
        .join(', ')
    : t('CRM_AI_AGENTS.LIST.NO_INBOXES');

const conversationRoute = handoff =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: handoff.conversation_id,
  });

onMounted(load);
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto">
    <div class="flex flex-col w-full max-w-4xl gap-6 px-6 py-5 mx-auto">
      <header class="flex flex-wrap items-start gap-3">
        <div class="flex flex-col min-w-0 gap-1">
          <h1 class="mb-0 text-xl font-medium text-n-slate-12">
            {{ t('CRM_AI_AGENTS.TITLE') }}
          </h1>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CRM_AI_AGENTS.DESCRIPTION') }}
          </p>
        </div>
        <Button
          data-testid="ai-agent-new"
          :label="t('CRM_AI_AGENTS.LIST.CREATE')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          class="ms-auto"
          @click="router.push(accountScopedRoute(ROUTES.NEW))"
        />
      </header>

      <AiSetupWarning />

      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="mb-0 text-sm text-n-ruby-11">
          {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_AI_AGENTS.RETRY')"
          variant="faded"
          size="sm"
          type="button"
          @click="load"
        />
      </div>
      <template v-else>
        <section class="flex flex-col gap-3">
          <p
            v-if="!agents.length"
            data-testid="ai-agents-empty"
            class="py-6 mb-0 text-sm text-center text-n-slate-11"
          >
            {{ t('CRM_AI_AGENTS.LIST.EMPTY') }}
          </p>
          <ul
            v-else
            class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
          >
            <li
              v-for="agent in agents"
              :key="agent.id"
              data-testid="ai-agent-row"
              class="flex flex-wrap items-center gap-3 px-4 py-3"
            >
              <button
                type="button"
                class="flex flex-col flex-1 min-w-0 gap-1 text-start"
                @click="openAgent(agent)"
              >
                <span class="flex items-center gap-2">
                  <span class="text-sm font-medium truncate text-n-slate-12">
                    {{ agent.name }}
                  </span>
                  <span
                    class="px-2 py-0.5 text-xs rounded-full"
                    :class="
                      agent.enabled
                        ? 'bg-n-teal-3 text-n-teal-11'
                        : 'bg-n-slate-3 text-n-slate-11'
                    "
                  >
                    {{
                      agent.enabled
                        ? t('CRM_AI_AGENTS.LIST.ON')
                        : t('CRM_AI_AGENTS.LIST.OFF')
                    }}
                  </span>
                </span>
                <span class="text-xs truncate text-n-slate-11">
                  {{ inboxesText(agent) }}
                </span>
              </button>
              <template v-if="confirmingId === agent.id">
                <span class="text-xs text-n-ruby-11">
                  {{ t('CRM_AI_AGENTS.LIST.CONFIRM_DELETE') }}
                </span>
                <Button
                  data-testid="ai-agent-confirm-delete"
                  :label="t('CRM_AI_AGENTS.LIST.DELETE')"
                  color="ruby"
                  size="sm"
                  type="button"
                  :is-loading="busyId === agent.id"
                  @click="removeAgent(agent)"
                />
                <Button
                  :label="t('CRM_AI_AGENTS.CANCEL')"
                  variant="faded"
                  color="slate"
                  size="sm"
                  type="button"
                  @click="confirmingId = null"
                />
              </template>
              <Button
                v-else
                data-testid="ai-agent-delete"
                :aria-label="t('CRM_AI_AGENTS.LIST.DELETE')"
                icon="i-lucide-trash-2"
                variant="ghost"
                color="slate"
                size="sm"
                type="button"
                @click="confirmingId = agent.id"
              />
            </li>
          </ul>
        </section>

        <section class="flex flex-col gap-3">
          <div class="flex flex-col gap-1">
            <h2 class="mb-0 text-base font-medium text-n-slate-12">
              {{ t('CRM_AI_AGENTS.HANDOFFS.TITLE') }}
            </h2>
            <p class="mb-0 text-sm text-n-slate-11">
              {{ t('CRM_AI_AGENTS.HANDOFFS.DESCRIPTION') }}
            </p>
          </div>
          <p
            v-if="!handoffs.length"
            data-testid="ai-handoffs-empty"
            class="mb-0 text-sm text-n-slate-11"
          >
            {{ t('CRM_AI_AGENTS.HANDOFFS.EMPTY') }}
          </p>
          <ul
            v-else
            class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
          >
            <li
              v-for="handoff in handoffs"
              :key="handoff.id"
              data-testid="ai-handoff-row"
              class="flex flex-wrap items-center gap-3 px-4 py-3"
            >
              <div class="flex flex-col flex-1 min-w-0 gap-1">
                <router-link
                  :to="conversationRoute(handoff)"
                  class="text-sm font-medium truncate text-n-slate-12 hover:underline"
                >
                  #{{ handoff.conversation_id }} ·
                  {{
                    handoff.contact_name ||
                    t('CRM_AI_AGENTS.HANDOFFS.NO_CONTACT')
                  }}
                </router-link>
                <span class="text-xs text-n-slate-11">
                  {{
                    t(`CRM_AI_AGENTS.REASONS.${handoff.reason.toUpperCase()}`)
                  }}
                  · {{ handoff.agent_name }} · {{ handoff.inbox_name }}
                </span>
                <span
                  v-if="handoff.summary"
                  class="text-xs text-n-slate-11 line-clamp-2"
                >
                  {{ handoff.summary }}
                </span>
              </div>
              <Button
                data-testid="ai-handoff-give-back"
                :label="t('CRM_AI_AGENTS.HANDOFFS.GIVE_BACK')"
                variant="faded"
                size="sm"
                type="button"
                :is-loading="busyId === `handoff-${handoff.id}`"
                @click="giveBack(handoff)"
              />
            </li>
          </ul>
        </section>
      </template>
    </div>
  </main>
</template>
