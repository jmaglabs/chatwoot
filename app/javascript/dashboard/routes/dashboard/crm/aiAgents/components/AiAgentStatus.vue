<script setup>
import { useI18n } from 'vue-i18n';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// Says whether the agent answers customers and what is in use, with the
// on/off switch. The switch acts right away.
defineProps({
  agent: { type: Object, required: true },
  hasChanges: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});
const emit = defineEmits(['toggle']);
const { t } = useI18n();
</script>

<template>
  <section
    data-testid="ai-agent-status"
    class="flex flex-col gap-2 px-4 py-3 border rounded-xl border-n-weak"
  >
    <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
      <span class="flex items-center gap-2">
        <Switch
          data-testid="ai-agent-enabled"
          :model-value="agent.enabled"
          :disabled="disabled"
          :aria-label="t('CRM_AI_AGENTS.STATUS.SWITCH', { name: agent.name })"
          @update:model-value="enabled => emit('toggle', enabled)"
        />
        <span class="text-sm font-medium text-n-slate-12">
          {{
            agent.enabled
              ? t('CRM_AI_AGENTS.STATUS.ON')
              : t('CRM_AI_AGENTS.STATUS.OFF')
          }}
        </span>
      </span>
      <span
        v-if="agent.published_version"
        data-testid="ai-agent-version"
        class="text-xs text-n-slate-11"
      >
        {{
          t('CRM_AI_AGENTS.STATUS.VERSION', { number: agent.published_version })
        }}
      </span>
      <span
        v-if="hasChanges"
        data-testid="ai-agent-unsaved"
        class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.STATUS.UNSAVED') }}
      </span>
      <span
        v-if="agent.has_draft"
        data-testid="ai-agent-draft"
        class="min-w-0 break-words px-2 py-0.5 text-xs rounded-full bg-n-amber-3 text-n-amber-11"
      >
        {{
          agent.draft_by_mcp
            ? t('CRM_AI_AGENTS.MCP.DRAFT_BY', { name: agent.draft_by_mcp })
            : t('CRM_AI_AGENTS.STATUS.DRAFT')
        }}
      </span>
    </div>
    <p class="mb-0 text-xs text-n-slate-11">
      {{
        agent.enabled
          ? t('CRM_AI_AGENTS.STATUS.ON_HELP')
          : t('CRM_AI_AGENTS.STATUS.OFF_HELP')
      }}
    </p>
  </section>
</template>
