<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAgentStoreAPI from 'dashboard/api/crmAiAgentStore';
import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import StoreChat from './StoreChat.vue';
import { providerName } from '../../../settings/crmAi/helpers';
import { STORE_LIMITS, storeErrorKey } from '../storeHelpers';

// "Criar meu agente": the assistant of the first setup interviews about one
// new agent and proposes it. Only "Criar agente" saves, and it is born off.
const props = defineProps({
  // [{ id, model }] providers with a key, cheapest first.
  providers: { type: Array, required: true },
});
const emit = defineEmits(['created']);

const { t } = useI18n();

const provider = props.providers[0];
const messages = ref([
  { role: 'assistant', content: t('CRM_AI_STORE.CREATE.FIRST_QUESTION') },
]);
const draft = ref('');
const ready = ref(false);
const isSending = ref(false);
const isProposing = ref(false);
const isSaving = ref(false);
const proposal = ref(null);
const form = reactive({
  name: '',
  description: '',
  instructions: '',
  handoff_message: '',
});

const answers = computed(
  () => messages.value.filter(message => message.role === 'user').length
);

const send = async () => {
  const text = draft.value.trim();
  messages.value.push({ role: 'user', content: text });
  draft.value = '';
  isSending.value = true;
  try {
    const { data } = await CrmAiAgentStoreAPI.interview(
      [...messages.value],
      provider.id
    );
    if (data.reply) {
      messages.value.push({ role: 'assistant', content: data.reply });
    }
    ready.value = Boolean(data.ready);
  } catch (error) {
    messages.value.pop();
    draft.value = text;
    useAlert(t(storeErrorKey(error)));
  } finally {
    isSending.value = false;
  }
};

const propose = async () => {
  isProposing.value = true;
  try {
    const { data } = await CrmAiAgentStoreAPI.proposal(
      [...messages.value],
      provider.id
    );
    Object.keys(form).forEach(key => {
      form[key] = data[key] || '';
    });
    proposal.value = data;
  } catch (error) {
    useAlert(t(storeErrorKey(error)));
  } finally {
    isProposing.value = false;
  }
};

const save = async () => {
  if (!form.name.trim() || isSaving.value) return;
  isSaving.value = true;
  try {
    const { data } = await CrmAiAgentStoreAPI.createAgent({
      ...form,
      provider: provider.id,
    });
    useAlert(t('CRM_AI_STORE.CREATE.SAVED'));
    emit('created', data.agent_id);
  } catch (error) {
    useAlert(error?.response?.data?.message || t('CRM_AI_STORE.ERRORS.SAVE'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="agent-interview"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h2 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{
          proposal
            ? t('CRM_AI_STORE.CREATE.REVIEW')
            : t('CRM_AI_STORE.CREATE.TITLE')
        }}
      </h2>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{
          t('CRM_AI_STORE.CREATE.COST', {
            provider: providerName(provider.id),
            model: provider.model,
          })
        }}
      </p>
    </div>

    <template v-if="!proposal">
      <StoreChat
        v-model:draft="draft"
        :messages="messages"
        :is-sending="isSending"
        :can-send="answers < STORE_LIMITS.INTERVIEW_TURNS"
        :max-length="STORE_LIMITS.INTERVIEW_MESSAGE"
        @send="send"
      />
      <div
        class="flex flex-col gap-2 pt-3 border-t border-n-weak sm:flex-row sm:items-center sm:justify-between"
      >
        <p class="min-w-0 mb-0 text-sm break-words text-n-slate-11">
          {{
            ready
              ? t('CRM_AI_STORE.CREATE.READY')
              : t('CRM_AI_STORE.CREATE.PROPOSE_HELP')
          }}
        </p>
        <Button
          class="self-start shrink-0"
          data-testid="agent-interview-propose"
          :label="t('CRM_AI_STORE.CREATE.PROPOSE')"
          icon="i-lucide-sparkles"
          size="sm"
          type="button"
          :is-loading="isProposing"
          :disabled="!answers || isSending || isProposing"
          @click="propose"
        />
      </div>
    </template>

    <form v-else class="flex flex-col gap-3" @submit.prevent="save">
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_STORE.CREATE.NAME') }}
        <input
          v-model="form.name"
          data-testid="agent-interview-name"
          type="text"
          class="w-full mb-0"
          :maxlength="STORE_LIMITS.NAME"
        />
      </label>
      <TextArea
        v-model="form.description"
        :label="t('CRM_AI_STORE.CREATE.SUMMARY')"
        :max-length="STORE_LIMITS.SUMMARY"
        auto-height
      />
      <TextArea
        v-model="form.instructions"
        data-testid="agent-interview-instructions"
        :label="t('CRM_AI_STORE.CREATE.INSTRUCTIONS')"
        :max-length="STORE_LIMITS.INSTRUCTIONS"
        auto-height
        min-height="8rem"
        max-height="20rem"
      />
      <TextArea
        v-model="form.handoff_message"
        :label="t('CRM_AI_STORE.CREATE.HANDOFF')"
        :max-length="STORE_LIMITS.HANDOFF_MESSAGE"
        auto-height
      />
      <div class="flex flex-wrap justify-end gap-2">
        <Button
          :label="t('CRM_AI_STORE.CREATE.BACK')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          @click="proposal = null"
        />
        <Button
          data-testid="agent-interview-save"
          :label="t('CRM_AI_STORE.CREATE.SAVE')"
          icon="i-lucide-check"
          size="sm"
          type="submit"
          :is-loading="isSaving"
          :disabled="!form.name.trim() || isSaving"
        />
      </div>
    </form>
  </section>
</template>
