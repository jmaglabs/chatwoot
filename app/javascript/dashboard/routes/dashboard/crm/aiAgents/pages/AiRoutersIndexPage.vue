<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiRoutersAPI from 'dashboard/api/crmAiRouters';
import Button from 'dashboard/components-next/button/Button.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { choiceName } from '../../../settings/crmAi/helpers';
import { ROUTES, apiErrorMessage, channelName } from '../helpers';

// Routers: each one reads the customer message and chooses the AI agent of that
// subject. A router never talks to the customer. Which inboxes it serves is
// chosen in the settings of each inbox.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const routers = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const confirmingId = ref(null);
const busyId = ref(null);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiRoutersAPI.get();
    routers.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openRouter = item =>
  router.push(accountScopedRoute(ROUTES.ROUTER_EDIT, { routerId: item.id }));

const toggleEnabled = async (item, enabled) => {
  busyId.value = item.id;
  try {
    const { data } = await CrmAiRoutersAPI.update(item.id, { enabled });
    routers.value = routers.value.map(row =>
      row.id === item.id ? data.payload : row
    );
    useAlert(
      enabled
        ? t('CRM_AI_ROUTERS.STATUS.TURNED_ON')
        : t('CRM_AI_ROUTERS.STATUS.TURNED_OFF')
    );
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
  }
};

const removeRouter = async item => {
  busyId.value = item.id;
  try {
    await CrmAiRoutersAPI.delete(item.id);
    routers.value = routers.value.filter(row => row.id !== item.id);
    useAlert(t('CRM_AI_ROUTERS.LIST.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
    confirmingId.value = null;
  }
};

const inboxesText = item =>
  item.inboxes?.length
    ? item.inboxes
        .map(inbox => `${inbox.name} (${channelName(inbox.channel_type)})`)
        .join(', ')
    : t('CRM_AI_AGENTS.LIST.NO_INBOXES');

// The agents of its subjects, each one once, and the fallback one.
const agentsText = item => {
  const names = [...new Set(item.intents.map(intent => intent.agent_name))];
  return [
    names.length
      ? t('CRM_AI_ROUTERS.LIST.AGENTS', { names: names.join(', ') })
      : t('CRM_AI_ROUTERS.LIST.NO_INTENTS'),
    item.fallback_agent_name &&
      t('CRM_AI_ROUTERS.LIST.FALLBACK', { name: item.fallback_agent_name }),
  ]
    .filter(Boolean)
    .join(' · ');
};

const modelText = item =>
  [choiceName(t, item.provider), item.model].filter(Boolean).join(' · ') ||
  t('CRM_AI_AGENTS.LIST.NO_MODEL');

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_ROUTERS.TITLE')"
    :description="t('CRM_AI_ROUTERS.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>
    <template #actions>
      <Button
        data-testid="ai-router-new"
        :label="t('CRM_AI_ROUTERS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="router.push(accountScopedRoute(ROUTES.ROUTER_NEW))"
      />
    </template>

    <AiSetupWarning />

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
    <template v-else>
      <section class="flex flex-col gap-3">
        <p
          v-if="!routers.length"
          data-testid="ai-routers-empty"
          class="py-6 mb-0 text-sm text-center text-n-slate-11"
        >
          {{ t('CRM_AI_ROUTERS.LIST.EMPTY') }}
        </p>
        <ul
          v-else
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="item in routers"
            :key="item.id"
            data-testid="ai-router-row"
            class="flex flex-wrap items-center gap-3 px-4 py-3"
          >
            <Switch
              data-testid="ai-router-enabled"
              :model-value="item.enabled"
              :disabled="busyId === item.id"
              :aria-label="
                t('CRM_AI_AGENTS.STATUS.SWITCH', { name: item.name })
              "
              @update:model-value="enabled => toggleEnabled(item, enabled)"
            />
            <button
              type="button"
              class="flex flex-col flex-1 min-w-0 gap-1 text-start"
              @click="openRouter(item)"
            >
              <span class="flex flex-wrap items-center gap-2">
                <span
                  class="min-w-0 text-sm font-medium break-words text-n-slate-12"
                >
                  {{ item.name }}
                </span>
                <span
                  v-if="!item.enabled"
                  data-testid="ai-router-off"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.STATUS.OFF') }}
                </span>
                <span
                  v-if="!item.provider_ready"
                  data-testid="ai-router-without-key"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-amber-3 text-n-amber-11"
                >
                  {{
                    item.provider
                      ? t('CRM_AI_AGENTS.LIST.PROVIDER_WITHOUT_KEY')
                      : t('CRM_AI_AGENTS.LIST.WITHOUT_PROVIDER')
                  }}
                </span>
              </span>
              <span class="text-xs break-words text-n-slate-11">
                {{ inboxesText(item) }}
              </span>
              <span
                data-testid="ai-router-model"
                class="text-xs break-words text-n-slate-11"
              >
                {{ modelText(item) }}
              </span>
              <span
                data-testid="ai-router-agents"
                class="text-xs break-words text-n-slate-11"
              >
                {{ agentsText(item) }}
              </span>
            </button>
            <template v-if="confirmingId === item.id">
              <span class="text-xs text-n-ruby-11">
                {{ t('CRM_AI_ROUTERS.LIST.CONFIRM_DELETE') }}
                <template v-if="item.inboxes?.length">
                  {{ t('CRM_AI_ROUTERS.LIST.IN_USE') }}
                </template>
              </span>
              <Button
                data-testid="ai-router-confirm-delete"
                :label="t('CRM_AI_AGENTS.LIST.DELETE')"
                color="ruby"
                size="sm"
                type="button"
                :is-loading="busyId === item.id"
                @click="removeRouter(item)"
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
              data-testid="ai-router-delete"
              :aria-label="t('CRM_AI_AGENTS.LIST.DELETE')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="slate"
              size="sm"
              type="button"
              @click="confirmingId = item.id"
            />
          </li>
        </ul>
      </section>
    </template>
  </CrmPageLayout>
</template>
