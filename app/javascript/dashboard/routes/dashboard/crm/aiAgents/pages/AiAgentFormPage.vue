<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiProviderModelFields from '../components/AiProviderModelFields.vue';
import AiSetupNotice from '../components/AiSetupNotice.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import {
  CAPABILITIES,
  FIXED_CAPABILITIES,
  LIMITS,
  ROLES,
  ROUTES,
  apiErrorMessage,
  buildPayload,
  channelName,
  emptyAgent,
  formFromAgent,
  providerChoiceProblem,
  setupProblem,
  toggledIds,
  validReplyLimit,
} from '../helpers';

// Create or edit one AI agent: its role (triage or specialist), its AI
// provider and model, what it knows, where it answers, which agents it may pass the
// conversation to and who takes over when it hands it to a person.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { accountScopedRoute } = useAccount();

const allInboxes = useMapGetter('inboxes/getInboxes');
const teams = useMapGetter('teams/getTeams');
const agents = useMapGetter('agents/getAgents');

const agentId = computed(() => route.params.agentId);
const isEditing = computed(() => Boolean(agentId.value));

const form = ref(emptyAgent());
// Provider and model as they are saved, when editing.
const savedChoice = ref(null);
const aiSettings = ref(null);
const otherAgents = ref([]);
const isLoading = ref(false);
const hasError = ref(false);
const isSaving = ref(false);
const errorMessage = ref('');

const inboxes = computed(() =>
  [...(allInboxes.value || [])].sort((first, second) =>
    (first.name || '').localeCompare(second.name || '', undefined, {
      sensitivity: 'base',
    })
  )
);

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const isInboxChecked = id => form.value.inbox_ids.includes(id);
const toggleInbox = (id, checked) => {
  form.value.inbox_ids = toggledIds(form.value.inbox_ids, id, checked);
};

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
      item => String(item.id) !== String(agentId.value)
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

const load = async () => {
  if (!isEditing.value) return;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAgentsAPI.show(agentId.value);
    form.value = formFromAgent(data.payload);
    const { provider, model } = form.value;
    savedChoice.value = { provider, model };
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const providers = computed(
  () => aiSettings.value?.provider_status?.providers || null
);
const hasNoKey = computed(() => setupProblem(aiSettings.value) === 'NO_KEY');
const isProviderWithoutKey = computed(() =>
  Boolean(
    providers.value &&
      form.value.provider &&
      !providers.value.some(
        item => item.id === form.value.provider && item.key_present
      )
  )
);

const CHOICE_ERRORS = {
  NO_KEY: () => t('CRM_AI_AGENTS.SETUP.NO_KEY'),
  PROVIDER: () => t('CRM_AI_AGENTS.FORM.PROVIDER_REQUIRED'),
  MODEL: () => t('CRM_AI_AGENTS.FORM.MODEL_REQUIRED'),
};

const validate = () => {
  if (!form.value.name.trim()) return t('CRM_AI_AGENTS.FORM.NAME_REQUIRED');
  const choice = providerChoiceProblem(
    form.value,
    savedChoice.value,
    aiSettings.value
  );
  if (choice) return CHOICE_ERRORS[choice]();
  if (!validReplyLimit(form.value.max_replies_per_conversation)) {
    return t('CRM_AI_AGENTS.FORM.REPLY_LIMIT_INVALID');
  }
  return '';
};

const save = async () => {
  errorMessage.value = validate();
  if (errorMessage.value) return;

  isSaving.value = true;
  const payload = buildPayload(form.value);
  try {
    if (isEditing.value) {
      await CrmAiAgentsAPI.update(agentId.value, payload);
    } else {
      await CrmAiAgentsAPI.create(payload);
    }
    useAlert(t('CRM_AI_AGENTS.FORM.SAVED'));
    router.push(accountScopedRoute(ROUTES.INDEX));
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

onMounted(() => {
  store.dispatch('teams/get');
  store.dispatch('agents/get');
  load();
  loadOtherAgents();
});
</script>

<template>
  <CrmPageLayout
    :title="
      isEditing
        ? t('CRM_AI_AGENTS.FORM.EDIT_TITLE')
        : t('CRM_AI_AGENTS.FORM.NEW_TITLE')
    "
    :back-url="accountScopedRoute(ROUTES.INDEX)"
    :back-label="t('CRM_AI_AGENTS.TITLE')"
  >
    <AiSetupWarning skip-no-key @loaded="aiSettings = $event" />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
    </p>
    <form
      v-else
      data-testid="ai-agent-form"
      class="flex flex-col gap-6"
      @submit.prevent="save"
    >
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
              <span class="text-xs text-n-slate-11">{{
                ROLE_HELP[role]()
              }}</span>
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
            :placeholder="
              t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION_PLACEHOLDER')
            "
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
          {{ t('CRM_AI_AGENTS.FORM.INBOXES') }}
        </h2>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.INBOXES_HELP') }}
        </p>
        <p v-if="!inboxes.length" class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.NO_INBOXES') }}
        </p>
        <ul
          v-else
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li v-for="inbox in inboxes" :key="inbox.id">
            <label
              data-testid="ai-agent-inbox"
              class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
            >
              <Checkbox
                :model-value="isInboxChecked(inbox.id)"
                @update:model-value="checked => toggleInbox(inbox.id, checked)"
              />
              <ChannelIcon :inbox="inbox" class="flex-shrink-0 size-4" />
              <span class="truncate">{{ inbox.name }}</span>
              <span class="text-xs ms-auto text-n-slate-11">
                {{ channelName(inbox.channel_type) }}
              </span>
            </label>
          </li>
        </ul>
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
                <span class="truncate">{{ other.name }}</span>
                <span
                  v-if="other.routing_description"
                  class="text-xs truncate text-n-slate-11"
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

      <p
        v-if="errorMessage"
        role="alert"
        data-testid="ai-agent-error"
        class="mb-0 text-sm text-n-ruby-11"
      >
        {{ errorMessage }}
      </p>
      <div class="flex gap-2">
        <Button
          data-testid="ai-agent-save"
          :label="t('CRM_AI_AGENTS.FORM.SAVE')"
          type="submit"
          :is-loading="isSaving"
          :disabled="isSaving"
        />
        <Button
          :label="t('CRM_AI_AGENTS.CANCEL')"
          variant="faded"
          color="slate"
          type="button"
          @click="router.push(accountScopedRoute(ROUTES.INDEX))"
        />
      </div>
    </form>
  </CrmPageLayout>
</template>
