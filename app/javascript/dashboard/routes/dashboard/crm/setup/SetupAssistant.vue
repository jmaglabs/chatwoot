<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmSetupAPI from 'dashboard/api/crmSetup';
import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { providerName } from '../../settings/crmAi/helpers';
import { ROUTES } from '../aiAgents/helpers';
import { ASSISTANT_LIMITS, assistantErrorKey } from './helpers';
import SetupProposal from './SetupProposal.vue';

// The assistant of the first agent: a short interview about the company with
// the account's own key (cheapest model), then a proposal the administrator
// reviews and edits. Only "Criar" saves, and the agent is born turned off.
// The first question is a fixed text, so nothing is spent until an answer.
const props = defineProps({
  // [{ id, model }] providers with a key, cheapest first.
  providers: { type: Array, default: () => [] },
});
const emit = defineEmits(['created']);

const { t } = useI18n();
const router = useRouter();
const { accountId } = useAccount();

const phase = ref('chat');
const provider = ref(props.providers[0]?.id || '');
const messages = ref([
  { role: 'assistant', content: t('CRM_SETUP.ASSISTANT.FIRST_QUESTION') },
]);
const draft = ref('');
const ready = ref(false);
const isSending = ref(false);
const isProposing = ref(false);
const isSaving = ref(false);
const proposal = ref(null);
const created = ref(null);

watch(
  () => props.providers,
  list => {
    if (!list.some(item => item.id === provider.value)) {
      provider.value = list[0]?.id || '';
    }
  }
);

const answers = computed(
  () => messages.value.filter(message => message.role === 'user').length
);
const canAnswer = computed(() => answers.value < ASSISTANT_LIMITS.TURNS);
const model = computed(
  () => props.providers.find(item => item.id === provider.value)?.model || ''
);

const showError = error =>
  useAlert(t(assistantErrorKey(error?.response?.data)));

const send = async () => {
  const text = draft.value.trim();
  if (!text || isSending.value || !canAnswer.value) return;
  messages.value.push({ role: 'user', content: text });
  draft.value = '';
  isSending.value = true;
  try {
    const { data } = await CrmSetupAPI.assistant(
      messages.value.map(message => ({ ...message })),
      provider.value
    );
    if (data?.reply) {
      messages.value.push({ role: 'assistant', content: data.reply });
    }
    ready.value = Boolean(data?.ready);
  } catch (error) {
    messages.value.pop();
    draft.value = text;
    showError(error);
  } finally {
    isSending.value = false;
  }
};

const buildProposal = async () => {
  if (!answers.value || isProposing.value) return;
  isProposing.value = true;
  try {
    const { data } = await CrmSetupAPI.proposal(
      messages.value.map(message => ({ ...message })),
      provider.value
    );
    proposal.value = data;
    phase.value = 'review';
  } catch (error) {
    showError(error);
  } finally {
    isProposing.value = false;
  }
};

const create = async payload => {
  if (isSaving.value) return;
  isSaving.value = true;
  try {
    const { data } = await CrmSetupAPI.apply({
      ...payload,
      provider: provider.value,
    });
    created.value = { ...data, name: payload.agent.name };
    phase.value = 'created';
    emit('created', data);
  } catch (error) {
    useAlert(
      error?.response?.data?.message || t('CRM_SETUP.ASSISTANT.ERRORS.SAVE')
    );
  } finally {
    isSaving.value = false;
  }
};

const openAgent = () => {
  const { href } = router.resolve({
    name: ROUTES.EDIT,
    params: { accountId: accountId.value, agentId: created.value.agent_id },
  });
  window.open(href, '_blank', 'noopener');
};

const onKeydown = event => {
  if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) send();
};
</script>

<template>
  <div
    class="flex flex-col gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="setup-assistant"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.ASSISTANT.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.ASSISTANT.HELP') }}
      </p>
      <p
        class="mb-0 text-body-main text-n-slate-11 break-words"
        data-testid="setup-assistant-cost"
      >
        {{
          t('CRM_SETUP.ASSISTANT.COST', {
            provider: providerName(provider),
            model,
          })
        }}
      </p>
    </div>

    <label
      v-if="providers.length > 1 && phase === 'chat'"
      class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12 sm:max-w-xs"
    >
      {{ t('CRM_SETUP.ASSISTANT.PROVIDER') }}
      <select
        v-model="provider"
        data-testid="setup-assistant-provider"
        class="w-full mb-0 ltr:pr-6 rtl:pl-6"
      >
        <option v-for="item in providers" :key="item.id" :value="item.id">
          {{ providerName(item.id) }}
        </option>
      </select>
    </label>

    <template v-if="phase === 'chat'">
      <ol class="flex flex-col gap-2 p-0 m-0 list-none" aria-live="polite">
        <li
          v-for="(message, index) in messages"
          :key="index"
          class="max-w-[85%] px-3 py-2 rounded-xl text-body-main whitespace-pre-line break-words"
          :class="
            message.role === 'user'
              ? 'self-end bg-n-brand/10 text-n-slate-12'
              : 'self-start bg-n-alpha-2 text-n-slate-12'
          "
          :data-testid="`setup-assistant-${message.role}`"
        >
          {{ message.content }}
        </li>
        <li
          v-if="isSending"
          class="self-start px-3 py-2 rounded-xl bg-n-alpha-2 text-body-main text-n-slate-11"
        >
          {{ t('CRM_SETUP.ASSISTANT.THINKING') }}
        </li>
      </ol>

      <form v-if="canAnswer" class="flex flex-col gap-2" @submit.prevent="send">
        <TextArea
          v-model="draft"
          data-testid="setup-assistant-input"
          :placeholder="t('CRM_SETUP.ASSISTANT.PLACEHOLDER')"
          :max-length="ASSISTANT_LIMITS.MESSAGE"
          :disabled="isSending || isProposing"
          auto-height
          min-height="3rem"
          max-height="10rem"
          @keydown="onKeydown"
        />
        <div class="flex flex-wrap items-center justify-end gap-2">
          <Button
            data-testid="setup-assistant-send"
            :label="t('CRM_SETUP.ASSISTANT.SEND')"
            icon="i-lucide-send"
            slate
            faded
            sm
            type="submit"
            :is-loading="isSending"
            :disabled="!draft.trim() || isSending || isProposing"
          />
        </div>
      </form>
      <p v-else class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.ASSISTANT.TURNS_DONE') }}
      </p>

      <div
        class="flex flex-col gap-2 pt-3 border-t border-n-weak sm:flex-row sm:items-center sm:justify-between"
      >
        <p class="mb-0 text-body-main text-n-slate-11 break-words min-w-0">
          {{
            ready
              ? t('CRM_SETUP.ASSISTANT.READY')
              : t('CRM_SETUP.ASSISTANT.PROPOSE_HELP')
          }}
        </p>
        <div class="shrink-0">
          <Button
            data-testid="setup-assistant-propose"
            :label="t('CRM_SETUP.ASSISTANT.PROPOSE')"
            icon="i-lucide-sparkles"
            sm
            :faded="!ready"
            type="button"
            :is-loading="isProposing"
            :disabled="!answers || isSending || isProposing"
            @click="buildProposal"
          />
        </div>
      </div>
    </template>

    <SetupProposal
      v-else-if="phase === 'review'"
      :proposal="proposal"
      :is-saving="isSaving"
      @back="phase = 'chat'"
      @create="create"
    />

    <div v-else class="flex flex-col gap-3" data-testid="setup-assistant-done">
      <p
        class="px-4 py-3 mb-0 rounded-xl bg-n-teal-3 text-n-teal-11 text-body-main break-words"
      >
        {{
          t('CRM_SETUP.ASSISTANT.CREATED', {
            name: created.name,
            facts: created.facts_count,
            articles: created.articles_count,
          })
        }}
      </p>
      <div>
        <Button
          data-testid="setup-assistant-open-agent"
          :label="t('CRM_SETUP.ASSISTANT.OPEN_AGENT')"
          icon="i-lucide-external-link"
          sm
          type="button"
          @click="openAgent"
        />
      </div>
    </div>
  </div>
</template>
