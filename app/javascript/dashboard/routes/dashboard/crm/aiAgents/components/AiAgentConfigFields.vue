<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import AiProviderModelFields from './AiProviderModelFields.vue';
import AiSetupNotice from './AiSetupNotice.vue';
import {
  CAPABILITIES,
  FIXED_CAPABILITIES,
  LIMITS,
  ROLES,
  setupProblem,
  toggledIds,
} from '../helpers';

// Fields of one AI agent that go through draft and versions: its role,
// provider and model, what it knows, which agents it may pass the conversation to, what it can do
// and who takes over when it hands the conversation to a person.
const props = defineProps({
  agentId: { type: [Number, String], default: null },
  aiSettings: { type: Object, default: null },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const store = useStore();

const teams = useMapGetter('teams/getTeams');
const agents = useMapGetter('agents/getAgents');
const otherAgents = ref([]);

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const providers = computed(
  () => props.aiSettings?.provider_status?.providers || null
);
const hasNoKey = computed(() => setupProblem(props.aiSettings) === 'NO_KEY');
const isProviderWithoutKey = computed(() =>
  Boolean(
    providers.value &&
      form.value.provider &&
      !providers.value.some(
        item => item.id === form.value.provider && item.key_present
      )
  )
);

const isRouteChecked = id => form.value.route_agent_ids.includes(id);
const toggleRoute = (id, checked) => {
  form.value.route_agent_ids = toggledIds(
    form.value.route_agent_ids,
    id,
    checked
  );
};

const ROLE_HELP = {
  triage: () => t('CRM_AI_AGENTS.FORM.ROLE_TRIAGE_HELP'),
  specialist: () => t('CRM_AI_AGENTS.FORM.ROLE_SPECIALIST_HELP'),
};
const ROLE_LABELS = {
  triage: () => t('CRM_AI_AGENTS.ROLES.TRIAGE'),
  specialist: () => t('CRM_AI_AGENTS.ROLES.SPECIALIST'),
};

// Every other agent of the account can receive the conversation.
const loadOtherAgents = async () => {
  try {
    const { data } = await CrmAiAgentsAPI.get();
    otherAgents.value = (data.payload || []).filter(
      item => String(item.id) !== String(props.agentId)
    );
  } catch (error) {
    otherAgents.value = [];
  }
};

const isFixedCapability = item => FIXED_CAPABILITIES.includes(item);
const isCapabilityChecked = item =>
  isFixedCapability(item) || form.value.capabilities.includes(item);
const toggleCapability = (item, checked) => {
  form.value.capabilities = toggledIds(form.value.capabilities, item, checked);
};

onMounted(() => {
  store.dispatch('teams/get');
  store.dispatch('agents/get');
  loadOtherAgents();
});
</script>

<template>
  <div class="flex flex-col gap-6">
    <section class="flex flex-col gap-4">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.NAME') }}
        <input
          v-model="form.name"
          data-testid="ai-agent-name"
          type="text"
          :maxlength="LIMITS.NAME"
          :placeholder="t('CRM_AI_AGENTS.FORM.NAME_PLACEHOLDER')"
          :class="fieldClass"
        />
      </label>
      <fieldset class="flex flex-col gap-2">
        <legend class="mb-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.ROLE') }}
        </legend>
        <label
          v-for="role in ROLES"
          :key="role"
          :data-testid="`ai-agent-role-${role}`"
          class="flex items-start gap-3 px-3 py-2 text-sm border cursor-pointer rounded-lg border-n-weak"
          :class="form.role === role ? 'border-n-brand' : ''"
        >
          <input
            v-model="form.role"
            type="radio"
            name="ai-agent-role"
            :value="role"
            class="mt-1"
          />
          <span class="flex flex-col">
            <span class="text-n-slate-12">{{ ROLE_LABELS[role]() }}</span>
            <span class="text-xs text-n-slate-11">{{ ROLE_HELP[role]() }}</span>
          </span>
        </label>
      </fieldset>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION') }}
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION_HELP') }}
        </span>
        <input
          v-model="form.routing_description"
          data-testid="ai-agent-routing-description"
          type="text"
          :maxlength="LIMITS.ROUTING_DESCRIPTION"
          :placeholder="t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION_PLACEHOLDER')"
          :class="fieldClass"
        />
      </label>
      <AiSetupNotice v-if="hasNoKey" problem="NO_KEY" />
      <template v-else>
        <AiProviderModelFields
          v-model:provider="form.provider"
          v-model:model="form.model"
          :providers="providers"
          :field-class="fieldClass"
        />
        <p
          v-if="isProviderWithoutKey"
          role="status"
          data-testid="ai-agent-provider-without-key"
          class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
        >
          {{ t('CRM_AI_AGENTS.FORM.PROVIDER_WITHOUT_KEY') }}
        </p>
      </template>
    </section>

    <section class="flex flex-col gap-4">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.INSTRUCTIONS') }}
        <textarea
          v-model="form.instructions"
          data-testid="ai-agent-instructions"
          rows="6"
          :maxlength="LIMITS.INSTRUCTIONS"
          :placeholder="t('CRM_AI_AGENTS.FORM.INSTRUCTIONS_PLACEHOLDER')"
          :class="fieldClass"
        />
        <span
          data-testid="ai-agent-instructions-count"
          class="text-xs text-end text-n-slate-11"
        >
          {{ form.instructions.length }} / {{ LIMITS.INSTRUCTIONS }}
        </span>
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.KNOWLEDGE') }}
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.KNOWLEDGE_HELP') }}
        </span>
        <textarea
          v-model="form.knowledge"
          data-testid="ai-agent-knowledge"
          rows="10"
          :maxlength="LIMITS.KNOWLEDGE"
          :class="fieldClass"
        />
        <span
          data-testid="ai-agent-knowledge-count"
          class="text-xs text-end text-n-slate-11"
        >
          {{ form.knowledge.length }} / {{ LIMITS.KNOWLEDGE }}
        </span>
      </label>
    </section>

    <section class="flex flex-col gap-2">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.ROUTES') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.ROUTES_HELP') }}
      </p>
      <p v-if="!otherAgents.length" class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.NO_ROUTES') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="other in otherAgents" :key="other.id">
          <label
            data-testid="ai-agent-route"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              :model-value="isRouteChecked(other.id)"
              @update:model-value="checked => toggleRoute(other.id, checked)"
            />
            <span class="flex flex-col min-w-0">
              <span class="break-words">
                {{ other.name }}
                <span
                  v-if="other.enabled === false"
                  data-testid="ai-agent-route-off"
                  class="text-xs text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.FORM.ROUTE_OFF') }}
                </span>
              </span>
              <span
                v-if="other.routing_description"
                class="text-xs break-words text-n-slate-11"
              >
                {{ other.routing_description }}
              </span>
            </span>
          </label>
        </li>
      </ul>
    </section>

    <section class="flex flex-col gap-2">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.CAPABILITIES') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.CAPABILITIES_HELP') }}
      </p>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="item in CAPABILITIES" :key="item">
          <label
            data-testid="ai-agent-capability"
            class="flex items-start gap-3 px-3 py-2 text-sm text-n-slate-12"
            :class="isFixedCapability(item) ? '' : 'cursor-pointer'"
          >
            <Checkbox
              class="mt-0.5 shrink-0"
              :model-value="isCapabilityChecked(item)"
              :disabled="isFixedCapability(item)"
              @update:model-value="checked => toggleCapability(item, checked)"
            />
            <span class="flex flex-col min-w-0">
              <span>{{
                t(`CRM_AI_AGENTS.CAPABILITIES.${item.toUpperCase()}`)
              }}</span>
              <span class="text-xs text-n-slate-11">
                {{ t(`CRM_AI_AGENTS.CAPABILITY_HELP.${item.toUpperCase()}`) }}
              </span>
            </span>
          </label>
        </li>
      </ul>
    </section>

    <section class="flex flex-col gap-4">
      <div class="flex flex-col gap-1">
        <h2 class="mb-0 text-sm font-medium text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_TITLE') }}
        </h2>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_HELP') }}
        </p>
      </div>
      <div class="grid gap-4 sm:grid-cols-2">
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_TEAM') }}
          <select
            v-model="form.handoff_team_id"
            data-testid="ai-agent-team"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
          >
            <option :value="null">
              {{ t('CRM_AI_AGENTS.FORM.NONE') }}
            </option>
            <option v-for="team in teams" :key="team.id" :value="team.id">
              {{ team.name }}
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_ASSIGNEE') }}
          <select
            v-model="form.handoff_assignee_id"
            data-testid="ai-agent-assignee"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
          >
            <option :value="null">
              {{ t('CRM_AI_AGENTS.FORM.NONE') }}
            </option>
            <option
              v-for="person in agents"
              :key="person.id"
              :value="person.id"
            >
              {{ person.name }}
            </option>
          </select>
        </label>
      </div>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE') }}
        <textarea
          v-model="form.handoff_message"
          data-testid="ai-agent-handoff-message"
          rows="2"
          :maxlength="LIMITS.HANDOFF_MESSAGE"
          :placeholder="t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE_PLACEHOLDER')"
          :class="fieldClass"
        />
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12 sm:w-1/2">
        {{ t('CRM_AI_AGENTS.FORM.REPLY_LIMIT') }}
        <input
          v-model="form.max_replies_per_conversation"
          data-testid="ai-agent-reply-limit"
          type="number"
          min="1"
          :max="LIMITS.MAX_REPLIES"
          :class="fieldClass"
        />
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.REPLY_LIMIT_HELP') }}
        </span>
      </label>
    </section>
  </div>
</template>
