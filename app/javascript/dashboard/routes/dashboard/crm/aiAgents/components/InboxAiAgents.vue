<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import InboxesAPI from 'dashboard/api/inboxes';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { LIMITS, ROUTES, apiErrorMessage, validReplyLimit } from '../helpers';

// Internal AI agents that answer in one inbox (inbox settings, automation
// tab). Checking an agent links it right away; an agent that is off stays
// linked and does not answer. The reply limit is one per inbox, for the whole
// conversation, even when it goes from one agent to another.
// While the inbox uses an external bot the list is locked (one mode per inbox).
const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  locked: { type: Boolean, default: false },
});
const emit = defineEmits(['linkedCount', 'loaded']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const agents = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const busyId = ref(null);
const errorMessage = ref('');
// What is typed, and what the server has (null until it loads).
const replyLimit = ref('');
const savedLimit = ref(null);
const isSavingLimit = ref(false);
// Bumped when a change is refused, so the checkbox redraws unchecked.
const revision = ref(0);

const linkedCount = computed(
  () => agents.value.filter(agent => agent.linked).length
);
watch(linkedCount, count => emit('linkedCount', count), { immediate: true });

const limitChanged = computed(
  () => Number(replyLimit.value) !== savedLimit.value
);

// What was typed in the limit and not saved yet stays when an agent changes.
const show = ({ agents: list, reply_limit: limit }) => {
  const keepTyped = savedLimit.value !== null && limitChanged.value;
  agents.value = list || [];
  savedLimit.value = limit;
  if (!keepTyped) replyLimit.value = limit;
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await InboxesAPI.getAiAgents(props.inboxId);
    show(data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
    // false when the list failed, so nobody reads it as "no agent here".
    emit('loaded', !hasError.value);
  }
};

// Sends one change; a refusal shows the reason of the server.
const save = async changes => {
  errorMessage.value = '';
  try {
    const { data } = await InboxesAPI.updateAiAgents(props.inboxId, changes);
    show(data.payload);
    return true;
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
    return false;
  }
};

const toggle = async (agent, checked) => {
  busyId.value = agent.id;
  const saved = await save(
    checked ? { add_agent_ids: [agent.id] } : { remove_agent_ids: [agent.id] }
  );
  if (saved) useAlert(t('CRM_AI_AGENTS.INBOX.SAVED'));
  else revision.value += 1;
  busyId.value = null;
};

const saveLimit = async () => {
  if (!validReplyLimit(replyLimit.value)) {
    errorMessage.value = t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_INVALID');
    return;
  }
  isSavingLimit.value = true;
  const saved = await save({ reply_limit: Number(replyLimit.value) });
  if (saved) useAlert(t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_SAVED'));
  isSavingLimit.value = false;
};

// Removes every internal agent from this inbox (before an external bot).
const unlinkAll = async () => {
  const ids = agents.value.filter(agent => agent.linked).map(({ id }) => id);
  if (await save({ remove_agent_ids: ids })) return true;
  await load();
  return false;
};

defineExpose({ unlinkAll, reload: load });

const roleLabel = agent =>
  agent.role === 'triage'
    ? t('CRM_AI_AGENTS.ROLES.TRIAGE')
    : t('CRM_AI_AGENTS.ROLES.SPECIALIST');

onMounted(load);
</script>

<template>
  <section class="flex flex-col gap-3" data-testid="inbox-ai-agents">
    <div class="flex flex-col gap-1">
      <h3 class="mb-0 text-heading-3 text-n-slate-12">
        {{ t('CRM_AI_AGENTS.INBOX.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{ t('CRM_AI_AGENTS.INBOX.DESC') }}
      </p>
    </div>
    <div v-if="isLoading" class="flex py-4">
      <Spinner />
    </div>
    <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
    </p>
    <template v-else>
      <p
        v-if="!agents.length"
        data-testid="inbox-ai-agents-empty"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.INBOX.EMPTY') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="agent in agents"
          :key="`${agent.id}-${revision}`"
          class="flex flex-col"
        >
          <label
            data-testid="inbox-ai-agent"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              :model-value="agent.linked"
              :disabled="locked || busyId === agent.id"
              @update:model-value="checked => toggle(agent, checked)"
            />
            <span
              class="flex flex-col flex-1 min-w-0 gap-1 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
            >
              <span class="flex flex-col min-w-0">
                <span class="break-words">{{ agent.name }}</span>
                <span
                  v-if="agent.routing_description"
                  class="text-xs break-words text-n-slate-11"
                >
                  {{ agent.routing_description }}
                </span>
              </span>
              <span class="flex flex-wrap gap-1 shrink-0">
                <span
                  v-if="!agent.enabled"
                  data-testid="inbox-ai-agent-off"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.STATUS.OFF') }}
                </span>
                <span
                  class="px-2 py-0.5 text-xs rounded-full"
                  :class="
                    agent.role === 'triage'
                      ? 'bg-n-violet-3 text-n-violet-11'
                      : 'bg-n-teal-3 text-n-teal-11'
                  "
                >
                  {{ roleLabel(agent) }}
                </span>
              </span>
            </span>
          </label>
          <!-- Out of the label: a click here must not tick the agent. -->
          <router-link
            v-if="!agent.enabled"
            data-testid="inbox-ai-agent-turn-on"
            :to="accountScopedRoute(ROUTES.EDIT, { agentId: agent.id })"
            class="self-start pb-2 text-xs font-medium underline ps-10 pe-3 text-n-slate-12"
          >
            {{ t('CRM_AI_AGENTS.INBOX.TURN_ON') }}
          </router-link>
        </li>
      </ul>
      <form
        v-if="agents.length"
        data-testid="inbox-ai-reply-limit-form"
        class="flex flex-col gap-1"
        novalidate
        @submit.prevent="saveLimit"
      >
        <label
          for="inbox-ai-reply-limit"
          class="mb-0 text-sm font-medium text-n-slate-12"
        >
          {{ t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT') }}
        </label>
        <div class="flex items-center gap-2">
          <input
            id="inbox-ai-reply-limit"
            v-model="replyLimit"
            data-testid="inbox-ai-reply-limit"
            type="number"
            min="1"
            :max="LIMITS.MAX_REPLIES"
            :disabled="locked"
            aria-describedby="inbox-ai-reply-limit-help"
            class="!w-28 px-3 py-2 !mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand disabled:opacity-50"
          />
          <Button
            data-testid="inbox-ai-reply-limit-save"
            :label="t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_SAVE')"
            type="submit"
            size="sm"
            class="shrink-0"
            :is-loading="isSavingLimit"
            :disabled="locked || isSavingLimit || !limitChanged"
          />
        </div>
        <p id="inbox-ai-reply-limit-help" class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_HELP') }}
        </p>
      </form>
      <p
        v-if="errorMessage"
        role="alert"
        data-testid="inbox-ai-agents-error"
        class="mb-0 text-sm text-n-ruby-11"
      >
        {{ errorMessage }}
      </p>
      <router-link
        :to="accountScopedRoute(ROUTES.INDEX)"
        class="text-sm font-medium underline text-n-slate-12"
      >
        {{ t('CRM_AI_AGENTS.INBOX.MANAGE') }}
      </router-link>
    </template>
  </section>
</template>
