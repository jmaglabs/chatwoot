<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAgentStoreAPI from 'dashboard/api/crmAiAgentStore';
import Button from 'dashboard/components-next/button/Button.vue';
import StoreChat from './StoreChat.vue';
import { STORE_LIMITS, storeErrorKey } from '../storeHelpers';

// Somebody of the company asks an agent for a text or a plan. Nothing is saved
// and the agent changes nothing; each request uses the account AI.
const props = defineProps({
  // { id, name, example }
  agent: { type: Object, required: true },
});

const { t } = useI18n();

const messages = ref([]);
const draft = ref('');
const isSending = ref(false);

const canSend = computed(
  () =>
    messages.value.filter(message => message.role === 'user').length <
    STORE_LIMITS.WORK_TURNS
);

const send = async () => {
  const text = draft.value.trim();
  messages.value.push({ role: 'user', content: text });
  draft.value = '';
  isSending.value = true;
  try {
    const { data } = await CrmAiAgentStoreAPI.ask(props.agent.id, [
      ...messages.value,
    ]);
    messages.value.push({ role: 'assistant', content: data.reply });
  } catch (error) {
    messages.value.pop();
    draft.value = text;
    useAlert(t(storeErrorKey(error)));
  } finally {
    isSending.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="agent-work"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h2 class="mb-0 text-heading-3 text-n-slate-12 [overflow-wrap:anywhere]">
        {{ t('CRM_AI_STORE.WORK.TITLE', { name: agent.name }) }}
      </h2>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CRM_AI_STORE.WORK.HELP') }}
      </p>
    </div>
    <div
      v-if="agent.example && !messages.length"
      class="flex flex-col items-start gap-1"
    >
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CRM_AI_STORE.WORK.EXAMPLE', { text: agent.example }) }}
      </p>
      <Button
        data-testid="agent-work-example"
        :label="t('CRM_AI_STORE.WORK.USE_EXAMPLE')"
        variant="faded"
        color="slate"
        size="xs"
        type="button"
        @click="draft = agent.example"
      />
    </div>
    <StoreChat
      v-model:draft="draft"
      copyable
      :messages="messages"
      :is-sending="isSending"
      :can-send="canSend"
      :max-length="STORE_LIMITS.WORK_MESSAGE"
      @send="send"
    />
    <Button
      v-if="messages.length && !isSending"
      class="self-start"
      data-testid="agent-work-new"
      :label="t('CRM_AI_STORE.CHAT.NEW')"
      icon="i-lucide-rotate-ccw"
      variant="ghost"
      color="slate"
      size="sm"
      type="button"
      @click="messages = []"
    />
  </section>
</template>
