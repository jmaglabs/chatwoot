<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import Button from 'dashboard/components-next/button/Button.vue';
import { apiErrorMessage } from '../helpers';
import { TOOL_LIMITS, mcpEntry, mcpParams, toolStatusText } from '../tools';

// The tools of a server MCP the agents may use. "Listar ferramentas" reads them
// from the server with what is on the form (nothing is saved, no tool is
// called); the administrator ticks the allowed ones. What is ticked is kept as
// the server described it then, so a change on the server does not reach the
// agents before someone lists and saves again.
const props = defineProps({
  toolId: { type: [Number, String], default: null },
  // What buildTool gives for the form.
  server: { type: Object, required: true },
});
const chosen = defineModel({ type: Array, required: true });
const { t } = useI18n();

const listed = ref(null);
const result = ref(null);
const isListing = ref(false);
const errorMessage = ref('');

const chosenNames = computed(() => chosen.value.map(item => item.name));
const isFull = computed(() => chosen.value.length >= TOOL_LIMITS.MCP_TOOLS);
// Before a listing, the saved choice; after it, what the server has, and the
// chosen tools the server no longer has (so they can be unticked).
const rows = computed(() => {
  if (!listed.value) return chosen.value.map(item => ({ ...item }));
  const names = listed.value.map(item => item.name);
  const gone = chosen.value
    .filter(item => !names.includes(item.name))
    .map(item => ({ ...item, gone: true }));
  return [...listed.value, ...gone];
});

const isChosen = item => chosenNames.value.includes(item.name);
const isDisabled = item =>
  !isChosen(item) && (item.too_large || item.gone || isFull.value);
const paramsText = item => {
  const list = mcpParams(item);
  if (!list.length) return '';
  const names = list
    .map(param => (param.required ? `${param.name}*` : param.name))
    .join(', ');
  const text = t('CRM_AI_TOOLS.MCP.PARAMS', { names });
  return list.some(param => param.required)
    ? `${text} ${t('CRM_AI_TOOLS.MCP.REQUIRED_HINT')}`
    : text;
};

const toggle = (item, checked) => {
  const others = chosen.value.filter(entry => entry.name !== item.name);
  chosen.value = checked ? [...others, mcpEntry(item)] : others;
};

// The tools still on the server get what the server says now.
const refreshChosen = tools => {
  const fresh = chosen.value.map(entry => {
    const item = tools.find(tool => tool.name === entry.name);
    return item && !item.too_large ? mcpEntry(item) : entry;
  });
  if (JSON.stringify(fresh) !== JSON.stringify(chosen.value)) {
    chosen.value = fresh;
  }
};

const list = async () => {
  if (isListing.value) return;
  isListing.value = true;
  errorMessage.value = '';
  result.value = null;
  try {
    const server = { ...props.server };
    delete server.mcp_tools;
    const { data } = await CrmAiToolsAPI.discover({
      ...server,
      ...(props.toolId ? { id: props.toolId } : {}),
    });
    result.value = data.payload;
    if (data.payload.ok) {
      listed.value = data.payload.tools;
      refreshChosen(data.payload.tools);
    }
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isListing.value = false;
  }
};
</script>

<template>
  <section
    data-testid="ai-tool-mcp"
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
  >
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TOOLS.MCP.TITLE') }}
      </h2>
      <p class="mb-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_TOOLS.MCP.HELP') }}
      </p>
    </div>
    <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
      <Button
        data-testid="ai-tool-mcp-list"
        :label="
          listed ? t('CRM_AI_TOOLS.MCP.RELIST') : t('CRM_AI_TOOLS.MCP.LIST')
        "
        icon="i-lucide-list-checks"
        variant="faded"
        size="sm"
        type="button"
        :is-loading="isListing"
        :disabled="isListing"
        @click="list"
      />
      <span
        data-testid="ai-tool-mcp-count"
        class="text-xs text-n-slate-11"
        :class="{ 'text-n-amber-11': isFull }"
      >
        {{
          t('CRM_AI_TOOLS.MCP.COUNT', {
            count: chosen.length,
            max: TOOL_LIMITS.MCP_TOOLS,
          })
        }}
      </span>
    </div>
    <p
      v-if="errorMessage"
      role="alert"
      data-testid="ai-tool-mcp-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorMessage }}
    </p>
    <p
      v-if="result"
      data-testid="ai-tool-mcp-result"
      class="flex flex-wrap items-center mb-0 text-sm gap-x-2 break-words"
      :class="result.ok ? 'text-n-teal-11' : 'text-n-ruby-11'"
    >
      <span
        class="shrink-0"
        :class="result.ok ? 'i-lucide-circle-check' : 'i-lucide-circle-alert'"
        aria-hidden="true"
      />
      <span class="min-w-0">
        {{
          result.ok
            ? t('CRM_AI_TOOLS.MCP.FOUND', { count: result.tools.length })
            : toolStatusText(t, result.status)
        }}
      </span>
      <span
        v-if="Number.isFinite(result.latency_ms)"
        class="text-xs text-n-slate-11"
      >
        {{ t('CRM_AI_TOOLS.TEST.LATENCY', { ms: result.latency_ms }) }}
      </span>
    </p>
    <p
      v-if="!rows.length && !result"
      data-testid="ai-tool-mcp-empty"
      class="mb-0 text-sm break-words text-n-slate-11"
    >
      {{ t('CRM_AI_TOOLS.MCP.EMPTY') }}
    </p>
    <ul v-if="rows.length" class="flex flex-col gap-2 p-0 m-0 list-none">
      <li
        v-for="item in rows"
        :key="item.name"
        data-testid="ai-tool-mcp-row"
        class="flex gap-3 p-3 rounded-lg bg-n-alpha-1"
      >
        <input
          :id="`ai-tool-mcp-${item.name}`"
          data-testid="ai-tool-mcp-check"
          type="checkbox"
          class="mt-0.5 shrink-0"
          :checked="isChosen(item)"
          :disabled="isDisabled(item)"
          @change="toggle(item, $event.target.checked)"
        />
        <label
          :for="`ai-tool-mcp-${item.name}`"
          class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12"
        >
          <span class="flex flex-wrap items-center gap-x-2 gap-y-1">
            <span class="min-w-0 font-medium [overflow-wrap:anywhere]">
              {{ item.title || item.name }}
            </span>
            <span
              v-if="item.read_only"
              data-testid="ai-tool-mcp-read-only"
              class="px-1.5 py-0.5 text-xs rounded bg-n-teal-3 text-n-teal-11"
            >
              {{ t('CRM_AI_TOOLS.MCP.READ_ONLY') }}
            </span>
          </span>
          <span
            v-if="item.title"
            class="font-mono text-xs [overflow-wrap:anywhere] text-n-slate-11"
          >
            {{ item.name }}
          </span>
          <span
            v-if="item.description"
            class="text-xs break-words text-n-slate-11"
          >
            {{ item.description }}
          </span>
          <span
            v-if="paramsText(item)"
            class="text-xs [overflow-wrap:anywhere] text-n-slate-11"
          >
            {{ paramsText(item) }}
          </span>
          <span
            v-if="item.too_large"
            data-testid="ai-tool-mcp-too-large"
            class="text-xs break-words text-n-amber-11"
          >
            {{ t('CRM_AI_TOOLS.MCP.TOO_LARGE') }}
          </span>
          <span
            v-if="item.gone"
            data-testid="ai-tool-mcp-gone"
            class="text-xs break-words text-n-amber-11"
          >
            {{ t('CRM_AI_TOOLS.MCP.GONE') }}
          </span>
        </label>
      </li>
    </ul>
  </section>
</template>
