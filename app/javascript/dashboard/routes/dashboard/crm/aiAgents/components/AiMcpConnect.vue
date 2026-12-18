<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';

// Address of the MCP server and what to paste in each AI. Right after an access
// is created the key is already in the examples; later nobody can see it again.
const props = defineProps({ token: { type: String, default: '' } });
const { t } = useI18n();

const SERVER = 'chatwoot-agentes';
const KEY_ENV = 'CHATWOOT_AGENTES_MCP_KEY';

const key = computed(
  () => props.token || t('CRM_AI_AGENTS.MCP.CONNECT.KEY_PLACEHOLDER')
);
const endpoint = computed(() => {
  const base = window.chatwootConfig?.hostURL || window.location.origin;
  return `${base.replace(/\/$/, '')}/mcp`;
});

const examples = computed(() => [
  {
    id: 'endpoint',
    label: t('CRM_AI_AGENTS.MCP.CONNECT.ENDPOINT'),
    code: endpoint.value,
  },
  {
    id: 'claude-code',
    label: 'Claude Code',
    help: t('CRM_AI_AGENTS.MCP.CONNECT.CLAUDE_CODE_HELP'),
    code: `claude mcp add --transport http ${SERVER} ${endpoint.value} --header "Authorization: Bearer ${key.value}"`,
  },
  {
    id: 'codex',
    label: 'Codex',
    help: t('CRM_AI_AGENTS.MCP.CONNECT.CODEX_HELP', {
      file: '~/.codex/config.toml',
    }),
    code: [
      `[mcp_servers.${SERVER}]`,
      `url = "${endpoint.value}"`,
      `bearer_token_env_var = "${KEY_ENV}"`,
    ].join('\n'),
  },
  {
    id: 'codex-key',
    label: t('CRM_AI_AGENTS.MCP.CONNECT.CODEX_KEY'),
    code: `export ${KEY_ENV}="${key.value}"`,
  },
  {
    id: 'other',
    label: t('CRM_AI_AGENTS.MCP.CONNECT.OTHER'),
    help: t('CRM_AI_AGENTS.MCP.CONNECT.OTHER_HELP'),
    code: JSON.stringify(
      {
        mcpServers: {
          [SERVER]: {
            type: 'http',
            url: endpoint.value,
            headers: { Authorization: `Bearer ${key.value}` },
          },
        },
      },
      null,
      2
    ),
  },
]);

const copy = async code => {
  await copyTextToClipboard(code);
  useAlert(t('CRM_AI_AGENTS.MCP.CONNECT.COPIED'));
};
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
    <div
      v-for="example in examples"
      :key="example.id"
      class="flex flex-col min-w-0 gap-1"
    >
      <div class="flex items-center justify-between gap-2">
        <span class="min-w-0 text-sm font-medium break-words text-n-slate-12">
          {{ example.label }}
        </span>
        <Button
          :data-testid="`ai-mcp-copy-${example.id}`"
          :label="t('CRM_AI_AGENTS.MCP.CONNECT.COPY')"
          icon="i-lucide-copy"
          variant="faded"
          color="slate"
          size="xs"
          type="button"
          class="shrink-0"
          @click="copy(example.code)"
        />
      </div>
      <p v-if="example.help" class="mb-0 text-xs break-words text-n-slate-11">
        {{ example.help }}
      </p>
      <pre
        class="p-3 m-0 overflow-x-auto text-xs whitespace-pre rounded-lg bg-n-alpha-2 text-n-slate-12"
        :data-testid="`ai-mcp-code-${example.id}`"
      ><code>{{ example.code }}</code></pre>
    </div>
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_AGENTS.MCP.CONNECT.CLAUDE_APP') }}
    </p>
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_AGENTS.MCP.CONNECT.CHATGPT') }}
    </p>
  </div>
</template>
