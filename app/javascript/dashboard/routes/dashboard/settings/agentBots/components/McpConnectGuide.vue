<script setup>
// Como ligar Claude, Codex e outros clientes MCP a um robô desta conta:
// endereço do servidor, onde pegar o token e exemplos de configuração.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';
import { MCP_ROUTE, MCP_SECTION_ID } from '../../../crm/aiAgents/helpers';

const { t } = useI18n();
const { accountScopedRoute, isModuleOn } = useAccount();

// Configuring the AI agents is another access, in Integrations > API e MCP.
const agentsRoute = computed(() => ({
  ...accountScopedRoute(MCP_ROUTE),
  hash: `#${MCP_SECTION_ID}`,
}));

const TOKEN_PLACEHOLDER = 'SEU_TOKEN_DO_ROBO';
const TOKEN_ENV = 'CHATWOOT_MCP_TOKEN';

const endpoint = computed(() => {
  const base = window.chatwootConfig?.hostURL || window.location.origin;
  return `${base.replace(/\/$/, '')}/mcp`;
});

const claudeCommand = computed(
  () =>
    `claude mcp add --transport http chatwoot ${endpoint.value} --header "Authorization: Bearer ${TOKEN_PLACEHOLDER}"`
);

const codexConfig = computed(() =>
  [
    '# ~/.codex/config.toml',
    '[mcp_servers.chatwoot]',
    `url = "${endpoint.value}"`,
    `bearer_token_env_var = "${TOKEN_ENV}"`,
    '',
    '# in the terminal, before starting Codex:',
    `# export ${TOKEN_ENV}=${TOKEN_PLACEHOLDER}`,
  ].join('\n')
);

const examples = computed(() => [
  { id: 'endpoint', label: t('AGENT_BOTS.MCP.ENDPOINT'), code: endpoint.value },
  {
    id: 'claude',
    label: t('AGENT_BOTS.MCP.CLAUDE'),
    code: claudeCommand.value,
  },
  { id: 'codex', label: t('AGENT_BOTS.MCP.CODEX'), code: codexConfig.value },
]);

const copy = async code => {
  await copyTextToClipboard(code);
  useAlert(t('AGENT_BOTS.MCP.COPIED'));
};
</script>

<template>
  <details
    class="mt-6 rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3"
    data-testid="mcp-connect-guide"
  >
    <summary class="cursor-pointer text-body-main font-medium text-n-slate-12">
      {{ t('AGENT_BOTS.MCP.TITLE') }}
    </summary>
    <div class="mt-3 flex flex-col gap-4 text-body-main text-n-slate-11">
      <p>{{ t('AGENT_BOTS.MCP.DESCRIPTION') }}</p>
      <p data-testid="mcp-agents-hint">
        {{ t('AGENT_BOTS.MCP.AGENTS_HINT') }}
        <RouterLink
          v-if="isModuleOn(FEATURE_FLAGS.AI_AGENTS)"
          :to="agentsRoute"
          class="underline text-n-blue-11"
        >
          {{ t('AGENT_BOTS.MCP.AGENTS_LINK') }}
        </RouterLink>
      </p>
      <ol class="list-decimal ps-5 flex flex-col gap-1">
        <li>{{ t('AGENT_BOTS.MCP.STEP_CREATE') }}</li>
        <li>{{ t('AGENT_BOTS.MCP.STEP_TOKEN') }}</li>
        <li>{{ t('AGENT_BOTS.MCP.STEP_INBOX') }}</li>
        <li>{{ t('AGENT_BOTS.MCP.STEP_CLIENT') }}</li>
      </ol>
      <div
        v-for="example in examples"
        :key="example.id"
        class="flex flex-col gap-1"
      >
        <div class="flex items-center justify-between gap-2">
          <span class="font-medium text-n-slate-12">{{ example.label }}</span>
          <Button
            :label="t('AGENT_BOTS.MCP.COPY')"
            icon="i-lucide-copy"
            xs
            slate
            faded
            class="shrink-0"
            :data-testid="`mcp-copy-${example.id}`"
            @click="copy(example.code)"
          />
        </div>
        <pre
          class="m-0 overflow-x-auto whitespace-pre rounded-lg bg-n-alpha-2 p-3 text-xs text-n-slate-12"
          :data-testid="`mcp-code-${example.id}`"
        ><code>{{ example.code }}</code></pre>
      </div>
      <p>{{ t('AGENT_BOTS.MCP.TOOLS') }}</p>
      <p>{{ t('AGENT_BOTS.MCP.SECURITY') }}</p>
    </div>
  </details>
</template>
