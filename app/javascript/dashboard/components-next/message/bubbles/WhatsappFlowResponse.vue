<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import BaseBubble from './Base.vue';
import { useMessageContext } from '../provider.js';
import { buildFlowResponseEntries } from '../helpers/whatsappFlowResponse.js';

const { content, contentAttributes } = useMessageContext();
const { t } = useI18n();

const flowResponse = computed(
  () => contentAttributes.value?.whatsappFlowResponse ?? {}
);

const title = computed(() => {
  const name = flowResponse.value.flowName;
  if (name) return t('WHATSAPP_FLOWS.RESPONSE.TITLE', { name });

  return content.value || t('CONVERSATION.WHATSAPP_FLOW_RESPONSE');
});

const responseEntries = computed(() =>
  buildFlowResponseEntries(flowResponse.value.responseJson ?? {}, {
    fieldLabels: flowResponse.value.fieldLabels ?? {},
    fieldOptions: flowResponse.value.fieldOptions ?? {},
    copiedFields: flowResponse.value.copiedFields ?? [],
    yes: t('WHATSAPP_FLOWS.RESPONSE.YES'),
    no: t('WHATSAPP_FLOWS.RESPONSE.NO'),
  })
);
</script>

<template>
  <BaseBubble
    class="px-4 py-3 min-w-64 max-w-lg"
    data-bubble-name="whatsapp-flow-response"
  >
    <div class="flex items-center gap-2 font-medium">
      <span class="i-lucide-clipboard-list size-4 shrink-0" />
      <span>{{ title }}</span>
    </div>
    <dl v-if="responseEntries.length" class="mt-3 space-y-3">
      <div v-for="entry in responseEntries" :key="entry.key">
        <dt class="text-xs text-n-slate-11">
          {{ entry.label }}
        </dt>
        <dd class="mt-0.5 whitespace-pre-wrap break-words">
          {{ entry.value }}
        </dd>
        <dd
          v-if="entry.copied"
          class="flex items-center gap-1 mt-0.5 text-xs text-n-slate-11"
          data-copied-field
        >
          <span class="i-lucide-user-check size-3" />
          {{ t('WHATSAPP_FLOWS.RESPONSE.COPIED') }}
        </dd>
      </div>
    </dl>
  </BaseBubble>
</template>
