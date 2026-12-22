<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ROUTES } from '../helpers';
import { MAX_AGENT_TOOLS, TOOL_MODES } from '../tools';

// "Ferramentas" of the agent form: which tools of other systems it may call, and
// how. "Só consulta" runs when the agent needs it; "Pode executar ação" first
// tells the customer what will be done and waits for a yes.
defineProps({
  fieldClass: { type: String, required: true },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
// The tools page stays with administrators (a tool sends data to other systems).
const { isAdmin } = useAdmin();

const tools = ref([]);
const isLoading = ref(true);
const hasError = ref(false);

const choices = computed(() => form.value.tool_choices || []);
const choiceOf = id => choices.value.find(choice => choice.tool_id === id);
const isFull = computed(() => choices.value.length >= MAX_AGENT_TOOLS);

// The server leaves out the choices of tools deleted since then.
const setChoices = list => {
  form.value.tool_choices = list;
};
const toggle = (tool, checked) => {
  const others = choices.value.filter(choice => choice.tool_id !== tool.id);
  if (!checked) {
    setChoices(others);
    return;
  }
  if (isFull.value) return;
  // A tool that changes data starts as "só consulta" too: the admin opts in.
  setChoices([...others, { tool_id: tool.id, mode: 'read' }]);
};
const setMode = (tool, mode) => {
  setChoices(
    choices.value.map(choice =>
      choice.tool_id === tool.id ? { ...choice, mode } : choice
    )
  );
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiToolsAPI.get();
    tools.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

onMounted(load);
</script>

<template>
  <section data-testid="ai-agent-tools" class="flex flex-col gap-2">
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('CRM_AI_TOOLS.AGENT.TITLE') }}
    </h2>
    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_AI_TOOLS.AGENT.HELP') }}
    </p>
    <div v-if="isLoading" class="flex py-2">
      <Spinner />
    </div>
    <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_AI_TOOLS.AGENT.LOAD_ERROR') }}
    </p>
    <p
      v-else-if="!tools.length"
      data-testid="ai-agent-tools-empty"
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ t('CRM_AI_TOOLS.AGENT.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="tool in tools"
        :key="tool.id"
        data-testid="ai-agent-tool"
        class="flex flex-col gap-2 px-3 py-2"
      >
        <label
          class="flex items-start gap-3 text-sm cursor-pointer text-n-slate-12"
        >
          <Checkbox
            class="mt-0.5 shrink-0"
            :model-value="Boolean(choiceOf(tool.id))"
            :disabled="!choiceOf(tool.id) && isFull"
            @update:model-value="checked => toggle(tool, checked)"
          />
          <span class="flex flex-col min-w-0">
            <span class="break-words">
              {{ tool.name }}
              <span
                v-if="!tool.enabled"
                data-testid="ai-agent-tool-off"
                class="px-2 py-0.5 ms-1 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
              >
                {{ t('CRM_AI_TOOLS.LIST.OFF') }}
              </span>
            </span>
            <span class="text-xs break-words text-n-slate-11 line-clamp-2">
              {{ tool.description }}
            </span>
            <span
              v-if="tool.kind === 'mcp'"
              data-testid="ai-agent-tool-mcp"
              class="text-xs break-words text-n-iris-11"
            >
              {{
                t('CRM_AI_TOOLS.AGENT.MCP', {
                  count: (tool.mcp_tools || []).length,
                })
              }}
            </span>
          </span>
        </label>
        <select
          v-if="choiceOf(tool.id)"
          data-testid="ai-agent-tool-mode"
          class="ms-7 !w-auto max-w-full ltr:pr-6 rtl:pl-6"
          :class="fieldClass"
          :value="choiceOf(tool.id).mode"
          :aria-label="t('CRM_AI_TOOLS.AGENT.MODE', { name: tool.name })"
          @change="setMode(tool, $event.target.value)"
        >
          <option v-for="mode in TOOL_MODES" :key="mode" :value="mode">
            {{ t(`CRM_AI_TOOLS.MODES.${mode.toUpperCase()}`) }}
          </option>
        </select>
      </li>
    </ul>
    <p v-if="tools.length" class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_AI_TOOLS.AGENT.MODE_HELP') }}
      {{ t('CRM_AI_TOOLS.AGENT.LIMIT', { max: MAX_AGENT_TOOLS }) }}
    </p>
    <router-link
      v-if="isAdmin"
      data-testid="ai-agent-tools-manage"
      :to="accountScopedRoute(ROUTES.TOOLS)"
      class="text-sm text-n-brand hover:underline w-fit"
    >
      {{ t('CRM_AI_TOOLS.AGENT.MANAGE') }}
    </router-link>
  </section>
</template>
