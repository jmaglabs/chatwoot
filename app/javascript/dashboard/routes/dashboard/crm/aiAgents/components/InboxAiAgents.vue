<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ROUTES, apiErrorMessage, toggledIds } from '../helpers';

// Internal AI agents that answer in one inbox (inbox settings, automation
// tab). Checking an agent links it right away; an agent that is off stays
// linked and does not answer.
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
// Bumped when a change is refused, so the checkbox redraws unchecked.
const revision = ref(0);

const inboxId = () => Number(props.inboxId);
const isLinked = agent => (agent.inbox_ids || []).includes(inboxId());
const linkedCount = computed(() => agents.value.filter(isLinked).length);
watch(linkedCount, count => emit('linkedCount', count), { immediate: true });

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAgentsAPI.get();
    agents.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
    // false when the list failed, so nobody reads it as "no agent here".
    emit('loaded', !hasError.value);
  }
};

const toggle = async (agent, checked) => {
  busyId.value = agent.id;
  errorMessage.value = '';
  try {
    const { data } = await CrmAiAgentsAPI.update(agent.id, {
      inbox_ids: toggledIds(agent.inbox_ids, inboxId(), checked),
    });
    agents.value = agents.value.map(item =>
      item.id === agent.id ? data.payload : item
    );
    useAlert(t('CRM_AI_AGENTS.INBOX.SAVED'));
  } catch (error) {
    revision.value += 1;
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    busyId.value = null;
  }
};

// Removes every internal agent from this inbox (before an external bot).
const unlinkAll = async () => {
  errorMessage.value = '';
  try {
    const updated = await Promise.all(
      agents.value.filter(isLinked).map(agent =>
        CrmAiAgentsAPI.update(agent.id, {
          inbox_ids: toggledIds(agent.inbox_ids, inboxId(), false),
        })
      )
    );
    const byId = Object.fromEntries(
      updated.map(({ data }) => [data.payload.id, data.payload])
    );
    agents.value = agents.value.map(item => byId[item.id] || item);
    return true;
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
    await load();
    return false;
  }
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
        <li v-for="agent in agents" :key="`${agent.id}-${revision}`">
          <label
            data-testid="inbox-ai-agent"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              :model-value="isLinked(agent)"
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
                  v-if="agent.enabled === false"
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
        </li>
      </ul>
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
