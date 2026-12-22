<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import InboxesAPI from 'dashboard/api/inboxes';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { LIMITS, ROUTES, apiErrorMessage, validReplyLimit } from '../helpers';

// Who answers in one inbox (inbox settings, automation tab): one AI agent, or
// one router that chooses the agent of each subject. The choice is saved right
// away; one that is off stays chosen and does not answer. The reply limit is one
// per inbox, for the whole conversation, even when it changes agents.
// WhatsApp Cloud API and WAHA inboxes can also show "typing…" to the customer
// while the AI prepares the answer (off by default).
// While the inbox uses an external bot the list is locked (one mode per inbox).
// voice: a "Ligação (Twilio)" inbox, where the agent talks on the phone; the
// reply limit and "typing…" are for messages, so they do not show.
const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  locked: { type: Boolean, default: false },
  voice: { type: Boolean, default: false },
});
const emit = defineEmits(['linkedCount', 'loaded']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const agents = ref([]);
const routers = ref([]);
// { type: 'agent' or 'router', id }, or null for nobody.
const answeredBy = ref(null);
const isLoading = ref(true);
const hasError = ref(false);
const isSaving = ref(false);
const errorMessage = ref('');
// What is typed, and what the server has (null until it loads).
const replyLimit = ref('');
const savedLimit = ref(null);
const isSavingLimit = ref(false);
// "typing…" for the customer: only where the provider has it.
const typingIndicator = ref(false);
const typingSupported = ref(false);
const typingMarksRead = ref(false);
const isSavingTyping = ref(false);
// Bumped when a change is refused, so the choice redraws as it was.
const revision = ref(0);

const isChosen = option =>
  answeredBy.value?.type === option.type && answeredBy.value.id === option.id;

const options = computed(() => [
  ...agents.value.map(agent => ({
    type: 'agent',
    id: agent.id,
    name: agent.name,
    help: agent.routing_description,
    enabled: agent.enabled,
    to: accountScopedRoute(ROUTES.EDIT, { agentId: agent.id }),
    turnOn: t('CRM_AI_AGENTS.INBOX.TURN_ON'),
  })),
  ...routers.value.map(router => ({
    type: 'router',
    id: router.id,
    name: router.name,
    help: router.agent_names.length
      ? t('CRM_AI_AGENTS.INBOX.ROUTER_AGENTS', {
          names: router.agent_names.join(', '),
        })
      : t('CRM_AI_ROUTERS.LIST.NO_INTENTS'),
    enabled: router.enabled,
    to: accountScopedRoute(ROUTES.ROUTER_EDIT, { routerId: router.id }),
    turnOn: t('CRM_AI_AGENTS.INBOX.TURN_ON_ROUTER'),
  })),
]);

watch(answeredBy, value => emit('linkedCount', value ? 1 : 0), {
  immediate: true,
});

const limitChanged = computed(
  () => Number(replyLimit.value) !== savedLimit.value
);

// What was typed in the limit and not saved yet stays when the choice changes.
const show = payload => {
  const { reply_limit: limit } = payload;
  const keepTyped = savedLimit.value !== null && limitChanged.value;
  agents.value = payload.agents || [];
  routers.value = payload.routers || [];
  answeredBy.value = payload.answered_by || null;
  typingIndicator.value = !!payload.typing_indicator;
  typingSupported.value = !!payload.typing_indicator_supported;
  typingMarksRead.value = !!payload.typing_indicator_marks_read;
  savedLimit.value = limit;
  if (!keepTyped) replyLimit.value = limit;
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await InboxesAPI.getAiAgents(props.inboxId);
    show(data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
    // false when the list failed, so nobody reads it as "no agent here".
    emit('loaded', !hasError.value);
  }
};

// Sends one change; a refusal shows the reason of the server.
const save = async changes => {
  errorMessage.value = '';
  try {
    const { data } = await InboxesAPI.updateAiAgents(props.inboxId, changes);
    show(data.payload);
    return true;
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
    return false;
  }
};

const choose = async ({ type, id }) => {
  isSaving.value = true;
  if (await save({ answered_by: { type, id } })) {
    useAlert(t('CRM_AI_AGENTS.INBOX.SAVED'));
  } else {
    revision.value += 1;
  }
  isSaving.value = false;
};

const saveLimit = async () => {
  if (!validReplyLimit(replyLimit.value)) {
    errorMessage.value = t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_INVALID');
    return;
  }
  isSavingLimit.value = true;
  const saved = await save({ reply_limit: Number(replyLimit.value) });
  if (saved) useAlert(t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_SAVED'));
  isSavingLimit.value = false;
};

const saveTyping = async event => {
  const on = event.target.checked;
  isSavingTyping.value = true;
  if (await save({ typing_indicator: on })) {
    useAlert(
      t(
        on
          ? 'CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_ON'
          : 'CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_OFF'
      )
    );
  } else {
    event.target.checked = typingIndicator.value;
  }
  isSavingTyping.value = false;
};

// Nobody internal answers here any more (before an external bot).
const unlinkAll = async () => {
  if (await save({ answered_by: null })) return true;
  await load();
  return false;
};

defineExpose({ unlinkAll, reload: load });

onMounted(load);
</script>

<template>
  <section class="flex flex-col gap-3" data-testid="inbox-ai-agents">
    <div class="flex flex-col gap-1">
      <h3 class="mb-0 text-heading-3 text-n-slate-12">
        {{ t('CRM_AI_AGENTS.INBOX.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{ t('CRM_AI_AGENTS.INBOX.DESC') }}
      </p>
    </div>
    <div v-if="isLoading" class="flex py-4">
      <Spinner />
    </div>
    <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
    </p>
    <template v-else>
      <p
        v-if="!options.length"
        data-testid="inbox-ai-agents-empty"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.INBOX.EMPTY') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="option in options"
          :key="`${option.type}-${option.id}-${revision}`"
          class="flex flex-col"
        >
          <label
            :data-testid="`inbox-ai-${option.type}`"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <input
              type="radio"
              name="inbox-ai-answered-by"
              class="shrink-0"
              :value="`${option.type}-${option.id}`"
              :checked="isChosen(option)"
              :disabled="locked || isSaving"
              @change="choose(option)"
            />
            <span
              class="flex flex-col flex-1 min-w-0 gap-1 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
            >
              <span class="flex flex-col min-w-0">
                <span class="break-words">{{ option.name }}</span>
                <span
                  v-if="option.help"
                  class="text-xs break-words text-n-slate-11"
                >
                  {{ option.help }}
                </span>
              </span>
              <span class="flex flex-wrap gap-1 shrink-0">
                <span
                  v-if="!option.enabled"
                  data-testid="inbox-ai-off"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.STATUS.OFF') }}
                </span>
                <span
                  v-if="option.type === 'router'"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-violet-3 text-n-violet-11"
                >
                  {{ t('CRM_AI_AGENTS.INBOX.ROUTER') }}
                </span>
              </span>
            </span>
          </label>
          <!-- Out of the label: a click here must not choose it. -->
          <router-link
            v-if="!option.enabled"
            data-testid="inbox-ai-turn-on"
            :to="option.to"
            class="self-start pb-2 text-xs font-medium underline ps-10 pe-3 text-n-slate-12"
          >
            {{ option.turnOn }}
          </router-link>
        </li>
      </ul>
      <form
        v-if="options.length && !voice"
        data-testid="inbox-ai-reply-limit-form"
        class="flex flex-col gap-1"
        novalidate
        @submit.prevent="saveLimit"
      >
        <label
          for="inbox-ai-reply-limit"
          class="mb-0 text-sm font-medium text-n-slate-12"
        >
          {{ t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT') }}
        </label>
        <div class="flex items-center gap-2">
          <input
            id="inbox-ai-reply-limit"
            v-model="replyLimit"
            data-testid="inbox-ai-reply-limit"
            type="number"
            min="1"
            :max="LIMITS.MAX_REPLIES"
            :disabled="locked"
            aria-describedby="inbox-ai-reply-limit-help"
            class="!w-28 px-3 py-2 !mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand disabled:opacity-50"
          />
          <Button
            data-testid="inbox-ai-reply-limit-save"
            :label="t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_SAVE')"
            type="submit"
            size="sm"
            class="shrink-0"
            :is-loading="isSavingLimit"
            :disabled="locked || isSavingLimit || !limitChanged"
          />
        </div>
        <p id="inbox-ai-reply-limit-help" class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.INBOX.REPLY_LIMIT_HELP') }}
        </p>
      </form>
      <label
        v-if="options.length && typingSupported && !voice"
        data-testid="inbox-ai-typing-indicator"
        class="flex items-start gap-3 mb-0 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          type="checkbox"
          class="mt-0.5 shrink-0"
          data-testid="inbox-ai-typing-indicator-input"
          :checked="typingIndicator"
          :disabled="locked || isSavingTyping"
          aria-describedby="inbox-ai-typing-indicator-help"
          @change="saveTyping"
        />
        <span class="flex flex-col min-w-0 gap-1">
          <span class="font-medium break-words">
            {{ t('CRM_AI_AGENTS.INBOX.TYPING_INDICATOR') }}
          </span>
          <span
            id="inbox-ai-typing-indicator-help"
            class="text-xs break-words text-n-slate-11"
          >
            {{ t('CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_HELP') }}
            <template v-if="typingMarksRead">
              {{ t('CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_MARKS_READ') }}
            </template>
          </span>
        </span>
      </label>
      <p
        v-if="errorMessage"
        role="alert"
        data-testid="inbox-ai-agents-error"
        class="mb-0 text-sm text-n-ruby-11"
      >
        {{ errorMessage }}
      </p>
      <router-link
        :to="accountScopedRoute(ROUTES.INDEX)"
        class="text-sm font-medium underline text-n-slate-12"
      >
        {{ t('CRM_AI_AGENTS.INBOX.MANAGE') }}
      </router-link>
    </template>
  </section>
</template>
