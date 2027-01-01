<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useAgentConfigText } from '../agentConfigText';

// What changes for the customers if the draft is published: each field that is
// different, as it is and as it would be, with the new and removed lines marked.
const props = defineProps({
  published: { type: Object, required: true },
  draft: { type: Object, required: true },
});

const { t } = useI18n();
const agents = ref([]);
const { FIELDS, fieldNames, valueText, loadKnowledge } =
  useAgentConfigText(agents);
const isOpen = ref(false);
const dialogRef = ref(null);

const same = field =>
  JSON.stringify(props.published[field]) === JSON.stringify(props.draft[field]);
const changed = computed(() =>
  Object.keys(FIELDS).filter(field => !same(field))
);

// Lines of `text`, marked when the other side does not have them.
const lines = (text, other) => {
  const known = new Set(String(other).split('\n'));
  return String(text)
    .split('\n')
    .map(line => ({ line, marked: Boolean(line.trim()) && !known.has(line) }));
};

const changes = computed(() =>
  changed.value.map(field => {
    const before = valueText(field, props.published);
    const after = valueText(field, props.draft);
    return {
      field,
      label: FIELDS[field](),
      sides: [
        {
          id: 'published',
          label: t('CRM_AI_AGENTS.CHANGES.PUBLISHED'),
          tag: 'del',
          color: 'bg-n-ruby-3 text-n-ruby-12',
          lines: lines(before, after),
        },
        {
          id: 'draft',
          label: t('CRM_AI_AGENTS.CHANGES.DRAFT'),
          tag: 'ins',
          color: 'bg-n-teal-3 text-n-teal-12',
          lines: lines(after, before),
        },
      ],
    };
  })
);

const open = async () => {
  // Only to name the other agents; without it they show as gone.
  const namesAgents = ['route_agent_ids', 'consult_agent_ids'].some(field =>
    changed.value.includes(field)
  );
  if (namesAgents && !agents.value.length) {
    const { data } = await CrmAiAgentsAPI.get().catch(() => ({ data: {} }));
    agents.value = data.payload || [];
  }
  // The names of the articles, files and funnels.
  if (
    ['knowledge_item_ids', 'knowledge_file_ids', 'filters'].some(field =>
      changed.value.includes(field)
    )
  ) {
    await loadKnowledge();
  }
  isOpen.value = true;
  await nextTick();
  dialogRef.value.open();
};
</script>

<template>
  <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
    <p
      data-testid="ai-agent-changed-fields"
      class="min-w-0 mb-0 text-sm break-words text-n-slate-12"
    >
      {{
        changed.length
          ? t('CRM_AI_AGENTS.CHANGES.FIELDS', { fields: fieldNames(changed) })
          : t('CRM_AI_AGENTS.CHANGES.NONE')
      }}
    </p>
    <Button
      v-if="changed.length"
      data-testid="ai-agent-compare"
      :label="t('CRM_AI_AGENTS.CHANGES.COMPARE')"
      variant="faded"
      color="slate"
      size="sm"
      type="button"
      @click="open"
    />
    <Dialog
      v-if="isOpen"
      ref="dialogRef"
      width="4xl"
      :title="t('CRM_AI_AGENTS.CHANGES.TITLE')"
      :description="t('CRM_AI_AGENTS.CHANGES.DESCRIPTION')"
      :show-confirm-button="false"
      :cancel-button-label="t('CRM_AI_AGENTS.VERSIONS.CLOSE')"
      @close="isOpen = false"
    >
      <div class="flex flex-col gap-6 overflow-y-auto max-h-[60vh]">
        <section
          v-for="change in changes"
          :key="change.field"
          data-testid="ai-agent-change"
          class="flex flex-col min-w-0 gap-2"
        >
          <h4 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ change.label }}
          </h4>
          <div class="grid min-w-0 grid-cols-1 gap-3 md:grid-cols-2">
            <div
              v-for="side in change.sides"
              :key="side.id"
              :data-testid="`ai-agent-change-${side.id}`"
              class="flex flex-col min-w-0 gap-1 p-3 border rounded-lg border-n-weak"
            >
              <span class="text-xs font-medium text-n-slate-11">
                {{ side.label }}
              </span>
              <div
                class="text-sm break-words whitespace-pre-wrap text-n-slate-12"
              >
                <component
                  :is="item.marked ? side.tag : 'div'"
                  v-for="(item, index) in side.lines"
                  :key="index"
                  class="block no-underline min-h-5"
                  :class="item.marked ? `px-1 rounded ${side.color}` : ''"
                >
                  {{ item.line }}
                </component>
              </div>
            </div>
          </div>
        </section>
      </div>
    </Dialog>
  </div>
</template>
