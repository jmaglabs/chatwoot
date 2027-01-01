<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import IntegrationCatalog from '../components/IntegrationCatalog.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ROUTES, apiErrorMessage } from '../helpers';

// Tools of other systems: an API address the AI agents may call. Each agent
// chooses, in its form, which ones it may use and how.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const tools = ref([]);
const meta = ref({});
const isLoading = ref(true);
const hasError = ref(false);
const confirmingId = ref(null);
const busyId = ref(null);

const isFull = computed(
  () =>
    Boolean(meta.value.max_tools) && tools.value.length >= meta.value.max_tools
);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiToolsAPI.get();
    tools.value = data.payload || [];
    meta.value = data.meta || {};
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openTool = item =>
  router.push(accountScopedRoute(ROUTES.TOOL_EDIT, { toolId: item.id }));

const connect = service =>
  router.push(accountScopedRoute(ROUTES.TOOL_NEW, {}, { service }));

const toggleEnabled = async (item, enabled) => {
  busyId.value = item.id;
  try {
    const { data } = await CrmAiToolsAPI.update(item.id, { enabled });
    tools.value = tools.value.map(row =>
      row.id === item.id ? data.payload : row
    );
    useAlert(
      enabled
        ? t('CRM_AI_TOOLS.STATUS.TURNED_ON')
        : t('CRM_AI_TOOLS.STATUS.TURNED_OFF')
    );
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
  }
};

const removeTool = async item => {
  busyId.value = item.id;
  try {
    await CrmAiToolsAPI.delete(item.id);
    tools.value = tools.value.filter(row => row.id !== item.id);
    useAlert(t('CRM_AI_TOOLS.LIST.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
    confirmingId.value = null;
  }
};

const agentsText = item =>
  item.agents?.length
    ? t('CRM_AI_TOOLS.LIST.AGENTS', {
        names: item.agents.map(agent => agent.name).join(', '),
      })
    : t('CRM_AI_TOOLS.LIST.NO_AGENTS');

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_TOOLS.TITLE')"
    :description="t('CRM_AI_TOOLS.DESCRIPTION')"
  >
    <template #actions>
      <Button
        data-testid="ai-tool-new"
        :label="t('CRM_AI_TOOLS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        :disabled="isFull"
        @click="router.push(accountScopedRoute(ROUTES.TOOL_NEW))"
      />
    </template>

    <p
      v-if="meta.encryption_available === false"
      role="status"
      data-testid="ai-tools-no-encryption"
      class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      {{ t('CRM_AI_TOOLS.ENCRYPTION_OFF') }}
    </p>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_TOOLS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <section v-else class="flex flex-col gap-3">
      <div
        v-if="!tools.length"
        data-testid="ai-tools-empty"
        class="flex flex-col gap-2 py-6 text-center"
      >
        <p class="mb-0 text-sm text-n-slate-12">
          {{ t('CRM_AI_TOOLS.LIST.EMPTY') }}
        </p>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_AI_TOOLS.LIST.EMPTY_HELP') }}
        </p>
      </div>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="item in tools"
          :key="item.id"
          data-testid="ai-tool-row"
          class="flex flex-wrap items-center gap-3 px-4 py-3"
        >
          <Switch
            data-testid="ai-tool-enabled"
            :model-value="item.enabled"
            :disabled="busyId === item.id"
            :aria-label="t('CRM_AI_TOOLS.LIST.SWITCH', { name: item.name })"
            @update:model-value="enabled => toggleEnabled(item, enabled)"
          />
          <button
            type="button"
            class="flex flex-col flex-1 min-w-0 gap-1 text-start"
            @click="openTool(item)"
          >
            <span class="flex flex-wrap items-center gap-2">
              <span
                class="min-w-0 text-sm font-medium break-words text-n-slate-12"
              >
                {{ item.name }}
              </span>
              <span
                v-if="item.kind === 'mcp'"
                data-testid="ai-tool-mcp-badge"
                class="px-2 py-0.5 text-xs rounded-full bg-n-iris-3 text-n-iris-11"
              >
                {{ t('CRM_AI_TOOLS.LIST.MCP_BADGE') }}
              </span>
              <span
                v-if="!item.enabled"
                data-testid="ai-tool-off"
                class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
              >
                {{ t('CRM_AI_TOOLS.LIST.OFF') }}
              </span>
            </span>
            <span
              data-testid="ai-tool-address"
              class="text-xs [overflow-wrap:anywhere] text-n-slate-11"
            >
              {{
                item.kind === 'mcp'
                  ? t('CRM_AI_TOOLS.LIST.MCP_ADDRESS', {
                      url: item.url,
                      count: (item.mcp_tools || []).length,
                    })
                  : `${item.http_method} ${item.url}`
              }}
            </span>
            <span
              data-testid="ai-tool-agents"
              class="text-xs break-words text-n-slate-11"
            >
              {{ agentsText(item) }}
            </span>
          </button>
          <template v-if="confirmingId === item.id">
            <span class="text-xs text-n-ruby-11">
              {{ t('CRM_AI_TOOLS.LIST.CONFIRM_DELETE') }}
              <template v-if="item.agents?.length">
                {{ t('CRM_AI_TOOLS.LIST.IN_USE') }}
              </template>
            </span>
            <Button
              data-testid="ai-tool-confirm-delete"
              :label="t('CRM_AI_TOOLS.LIST.DELETE')"
              color="ruby"
              size="sm"
              type="button"
              :is-loading="busyId === item.id"
              @click="removeTool(item)"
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
            data-testid="ai-tool-delete"
            :aria-label="t('CRM_AI_TOOLS.LIST.DELETE')"
            icon="i-lucide-trash-2"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            @click="confirmingId = item.id"
          />
        </li>
      </ul>
      <p
        v-if="isFull"
        data-testid="ai-tools-full"
        class="mb-0 text-xs text-n-slate-11"
      >
        {{ t('CRM_AI_TOOLS.LIST.LIMIT', { max: meta.max_tools }) }}
      </p>
      <IntegrationCatalog
        class="pt-3 mt-3 border-t border-n-weak"
        :tools="tools"
        :is-full="isFull"
        @connect="connect"
      />
    </section>
  </CrmPageLayout>
</template>
