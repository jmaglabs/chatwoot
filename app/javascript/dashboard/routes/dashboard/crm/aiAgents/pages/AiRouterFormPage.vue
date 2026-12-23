<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiRoutersAPI from 'dashboard/api/crmAiRouters';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiAgentInboxes from '../components/AiAgentInboxes.vue';
import AiProviderModelFields from '../components/AiProviderModelFields.vue';
import AiRouterIntents from '../components/AiRouterIntents.vue';
import AiRouterTest from '../components/AiRouterTest.vue';
import AiSetupNotice from '../components/AiSetupNotice.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { providerReady } from '../../../settings/crmAi/helpers';
import {
  ROUTES,
  apiErrorMessage,
  providerChoiceProblem,
  setupProblem,
} from '../helpers';
import {
  ROUTER_LIMITS,
  buildRouter,
  emptyRouter,
  formFromRouter,
  isIntentIncomplete,
} from '../routers';

// Create one router, or edit it. Saving takes effect right away, and so does the
// on/off switch, which is saved alone. The inboxes are chosen in the settings
// of each inbox.
const { t } = useI18n();
const route = useRoute();
const vueRouter = useRouter();
const { accountScopedRoute } = useAccount();

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const routerId = computed(() => route.params.routerId);
const isEditing = computed(() => Boolean(routerId.value));

const saved = ref(null);
const form = ref(emptyRouter());
const savedConfig = ref('');
const agents = ref([]);
const funnels = ref([]);
const aiSettings = ref(null);
const isLoading = ref(true);
const hasError = ref(false);
const errorMessage = ref('');
// Name of the action in progress: save or enabled.
const busy = ref('');

const config = computed(() => buildRouter(form.value));
const hasChanges = computed(
  () => isEditing.value && JSON.stringify(config.value) !== savedConfig.value
);
const providers = computed(
  () => aiSettings.value?.provider_status?.providers || null
);
const hasNoKey = computed(() => setupProblem(aiSettings.value) === 'NO_KEY');
const isProviderWithoutKey = computed(() =>
  Boolean(
    providers.value &&
      form.value.provider &&
      !providers.value.some(
        item => item.id === form.value.provider && providerReady(item)
      )
  )
);
const agentLabel = agent =>
  agent.enabled
    ? agent.name
    : t('CRM_AI_ROUTERS.FORM.AGENT_OFF', { name: agent.name });

const open = payload => {
  saved.value = payload;
  form.value = formFromRouter(payload);
  savedConfig.value = JSON.stringify(config.value);
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [list, router, funnelList] = await Promise.all([
      CrmAiAgentsAPI.get(),
      isEditing.value ? CrmAiRoutersAPI.show(routerId.value) : null,
      // Only for the destination of the intents: the form works without it.
      CrmFunnelsAPI.get().catch(() => null),
    ]);
    agents.value = list.data.payload || [];
    funnels.value = funnelList?.data?.payload || [];
    if (router) open(router.data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const CHOICE_ERRORS = {
  NO_KEY: () => t('CRM_AI_AGENTS.SETUP.NO_KEY'),
  PROVIDER: () => t('CRM_AI_ROUTERS.FORM.PROVIDER_REQUIRED'),
  MODEL: () => t('CRM_AI_ROUTERS.FORM.MODEL_REQUIRED'),
};
const validate = () => {
  if (!form.value.name.trim()) return t('CRM_AI_ROUTERS.FORM.NAME_REQUIRED');
  const choice = providerChoiceProblem(
    form.value,
    saved.value,
    aiSettings.value
  );
  if (choice) return CHOICE_ERRORS[choice]();
  return form.value.intents.some(isIntentIncomplete)
    ? t('CRM_AI_ROUTERS.FORM.INTENT_INCOMPLETE')
    : '';
};

// Runs one action; a refusal shows the reason of the server.
const run = async (name, action) => {
  busy.value = name;
  errorMessage.value = '';
  try {
    await action();
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    busy.value = '';
  }
};

const create = () =>
  run('save', async () => {
    const { data } = await CrmAiRoutersAPI.create({
      ...config.value,
      enabled: false,
    });
    useAlert(t('CRM_AI_ROUTERS.FORM.CREATED'));
    vueRouter.replace(
      accountScopedRoute(ROUTES.ROUTER_EDIT, { routerId: data.payload.id })
    );
  });

const update = () =>
  run('save', async () => {
    const { data } = await CrmAiRoutersAPI.update(routerId.value, config.value);
    open(data.payload);
    useAlert(t('CRM_AI_ROUTERS.FORM.SAVED'));
  });

const submit = () => {
  errorMessage.value = validate();
  if (errorMessage.value) return;
  if (isEditing.value) update();
  else create();
};

// Saved alone; what is on the form stays as it is.
const toggleEnabled = enabled =>
  run('enabled', async () => {
    const { data } = await CrmAiRoutersAPI.update(routerId.value, { enabled });
    saved.value = data.payload;
    useAlert(
      enabled
        ? t('CRM_AI_ROUTERS.STATUS.TURNED_ON')
        : t('CRM_AI_ROUTERS.STATUS.TURNED_OFF')
    );
  });

// It is turned on with what is saved, so changes on the screen come first.
const mustSaveFirst = computed(() => !saved.value?.enabled && hasChanges.value);
const statusHelp = computed(() => {
  if (mustSaveFirst.value) return t('CRM_AI_ROUTERS.STATUS.SAVE_FIRST');
  return saved.value.enabled
    ? t('CRM_AI_ROUTERS.STATUS.ON_HELP')
    : t('CRM_AI_ROUTERS.STATUS.OFF_HELP');
});

watch(
  routerId,
  () => {
    saved.value = null;
    form.value = emptyRouter();
    errorMessage.value = '';
    load();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="
      isEditing
        ? saved?.name || t('CRM_AI_ROUTERS.FORM.EDIT_TITLE')
        : t('CRM_AI_ROUTERS.FORM.NEW_TITLE')
    "
    :back-url="accountScopedRoute(ROUTES.ROUTERS)"
    :back-label="t('CRM_AI_ROUTERS.TITLE')"
  >
    <AiSetupWarning skip-no-key @loaded="aiSettings = $event" />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_ROUTERS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <div
      v-else-if="!agents.length"
      data-testid="ai-router-no-agents"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_AI_ROUTERS.FORM.NO_AGENTS') }}
      </p>
      <Button
        :label="t('CRM_AI_ROUTERS.FORM.NEW_AGENT')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="vueRouter.push(accountScopedRoute(ROUTES.NEW))"
      />
    </div>
    <template v-else>
      <section
        v-if="saved"
        data-testid="ai-router-status"
        class="flex flex-col gap-2 px-4 py-3 border rounded-xl border-n-weak"
      >
        <span class="flex items-center gap-2">
          <Switch
            data-testid="ai-router-enabled"
            :model-value="saved.enabled"
            :disabled="Boolean(busy) || mustSaveFirst"
            :aria-label="t('CRM_AI_AGENTS.STATUS.SWITCH', { name: saved.name })"
            @update:model-value="toggleEnabled"
          />
          <span class="text-sm font-medium text-n-slate-12">
            {{
              saved.enabled
                ? t('CRM_AI_AGENTS.STATUS.ON')
                : t('CRM_AI_AGENTS.STATUS.OFF')
            }}
          </span>
        </span>
        <p class="mb-0 text-xs text-n-slate-11">{{ statusHelp }}</p>
      </section>
      <AiAgentInboxes v-if="saved" :inboxes="saved.inboxes || []" />

      <form
        data-testid="ai-router-form"
        class="flex flex-col gap-6"
        novalidate
        @submit.prevent="submit"
      >
        <section class="flex flex-col gap-4">
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_AGENTS.FORM.NAME') }}
            <input
              v-model="form.name"
              data-testid="ai-router-name"
              type="text"
              :maxlength="ROUTER_LIMITS.NAME"
              :placeholder="t('CRM_AI_ROUTERS.FORM.NAME_PLACEHOLDER')"
              :class="fieldClass"
            />
          </label>
          <AiSetupNotice v-if="hasNoKey" problem="NO_KEY" />
          <template v-else>
            <AiProviderModelFields
              v-model:provider="form.provider"
              v-model:model="form.model"
              :providers="providers"
              test-prefix="ai-router"
              :field-class="fieldClass"
            />
            <p
              v-if="isProviderWithoutKey"
              role="status"
              data-testid="ai-router-provider-without-key"
              class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
            >
              {{ t('CRM_AI_ROUTERS.FORM.PROVIDER_WITHOUT_KEY') }}
            </p>
            <p v-else class="mb-0 text-xs text-n-slate-11">
              {{ t('CRM_AI_ROUTERS.FORM.MODEL_HELP') }}
            </p>
          </template>
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_ROUTERS.FORM.CONTEXT_MESSAGES') }}
            <input
              v-model="form.context_messages"
              data-testid="ai-router-context"
              type="number"
              min="0"
              :max="ROUTER_LIMITS.CONTEXT_MESSAGES"
              class="!w-28"
              :class="fieldClass"
            />
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_AI_ROUTERS.FORM.CONTEXT_MESSAGES_HELP') }}
            </span>
          </label>
        </section>

        <AiRouterIntents
          v-model="form.intents"
          :agents="agents"
          :funnels="funnels"
          :field-class="fieldClass"
        />

        <section class="flex flex-col gap-4">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_ROUTERS.FORM.DOUBT') }}
          </h2>
          <div class="grid gap-4 sm:grid-cols-2">
            <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
              {{ t('CRM_AI_ROUTERS.FORM.FALLBACK') }}
              <select
                v-model="form.fallback_agent_id"
                data-testid="ai-router-fallback"
                class="ltr:pr-6 rtl:pl-6"
                :class="fieldClass"
              >
                <option :value="null">
                  {{ t('CRM_AI_ROUTERS.FORM.CHOOSE_AGENT') }}
                </option>
                <option
                  v-for="agent in agents"
                  :key="agent.id"
                  :value="agent.id"
                >
                  {{ agentLabel(agent) }}
                </option>
              </select>
              <span class="text-xs text-n-slate-11">
                {{ t('CRM_AI_ROUTERS.FORM.FALLBACK_HELP') }}
              </span>
            </label>
            <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
              {{ t('CRM_AI_ROUTERS.FORM.MIN_CONFIDENCE') }}
              <input
                v-model="form.min_confidence"
                data-testid="ai-router-min-confidence"
                type="number"
                min="0"
                max="100"
                :class="fieldClass"
              />
              <span class="text-xs text-n-slate-11">
                {{ t('CRM_AI_ROUTERS.FORM.MIN_CONFIDENCE_HELP') }}
              </span>
            </label>
          </div>
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_ROUTERS.FORM.SWITCH_MESSAGE') }}
            <textarea
              v-model="form.switch_message"
              data-testid="ai-router-switch-message"
              rows="2"
              :maxlength="ROUTER_LIMITS.SWITCH_MESSAGE"
              :placeholder="t('CRM_AI_ROUTERS.FORM.SWITCH_MESSAGE_PLACEHOLDER')"
              :class="fieldClass"
            />
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_AI_ROUTERS.FORM.SWITCH_MESSAGE_HELP') }}
            </span>
          </label>
        </section>
      </form>

      <AiRouterTest
        :key="routerId"
        :router-id="saved?.id"
        :config="config"
        :field-class="fieldClass"
      />

      <!-- Reaches the edge of the screen, past the padding of the page, and on
           phones leaves the corner to the floating menu button. -->
      <div
        class="sticky z-10 flex flex-col gap-2 py-3 -bottom-24 md:-bottom-8 ps-16 md:ps-0 border-t border-n-weak bg-n-surface-1"
      >
        <p
          v-if="errorMessage"
          role="alert"
          data-testid="ai-router-error"
          class="mb-0 text-sm break-words text-n-ruby-11"
        >
          {{ errorMessage }}
        </p>
        <p v-if="!isEditing" class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_ROUTERS.FORM.CREATE_HELP') }}
        </p>
        <div class="flex flex-wrap gap-2">
          <Button
            data-testid="ai-router-save"
            :label="
              isEditing
                ? t('CRM_AI_ROUTERS.FORM.SAVE')
                : t('CRM_AI_ROUTERS.FORM.CREATE')
            "
            type="button"
            size="sm"
            :is-loading="busy === 'save'"
            :disabled="Boolean(busy) || (isEditing && !hasChanges)"
            @click="submit"
          />
          <Button
            v-if="!isEditing"
            :label="t('CRM_AI_AGENTS.CANCEL')"
            variant="faded"
            color="slate"
            type="button"
            size="sm"
            @click="vueRouter.push(accountScopedRoute(ROUTES.ROUTERS))"
          />
        </div>
      </div>
    </template>
  </CrmPageLayout>
</template>
