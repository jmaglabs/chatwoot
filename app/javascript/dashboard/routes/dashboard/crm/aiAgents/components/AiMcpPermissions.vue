<script setup>
import { useI18n } from 'vue-i18n';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { MCP_PERMISSIONS } from '../helpers';

// What an external AI may do with its access. Reading is always allowed.
defineProps({
  permissions: { type: Object, required: true },
  disabled: { type: Boolean, default: false },
});
const emit = defineEmits(['change']);
const { t } = useI18n();

const TEXTS = {
  can_save_drafts: {
    label: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.DRAFTS'),
    help: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.DRAFTS_HELP'),
  },
  can_write_articles: {
    label: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.ARTICLES'),
    help: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.ARTICLES_HELP'),
  },
  can_test: {
    label: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.TEST'),
    help: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.TEST_HELP'),
  },
  can_publish: {
    label: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.PUBLISH'),
    help: () => t('CRM_AI_AGENTS.MCP.PERMISSIONS.PUBLISH_HELP'),
  },
};
</script>

<template>
  <div class="flex flex-col gap-3">
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_AGENTS.MCP.PERMISSIONS.ALWAYS') }}
    </p>
    <div
      v-for="name in MCP_PERMISSIONS"
      :key="name"
      class="flex items-start gap-3"
    >
      <Switch
        class="mt-0.5"
        :data-testid="`ai-mcp-${name}`"
        :model-value="permissions[name]"
        :disabled="disabled"
        :aria-label="TEXTS[name].label()"
        @update:model-value="value => emit('change', name, value)"
      />
      <div class="flex flex-col min-w-0">
        <span class="text-sm break-words text-n-slate-12">
          {{ TEXTS[name].label() }}
        </span>
        <span class="text-xs break-words text-n-slate-11">
          {{ TEXTS[name].help() }}
        </span>
      </div>
    </div>
  </div>
</template>
