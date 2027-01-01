<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import {
  AiTeamActivitiesAPI,
  AiTeamAgentsAPI,
  AiTeamSchedulesAPI,
  AiTeamThreadsAPI,
} from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiTeamVoiceTalk from './AiTeamVoiceTalk.vue';
import {
  AGENT_KINDS,
  DECISION_ACTIONS,
  addLearningRun,
  agentNameKey,
  apiError,
  decisionLabel,
  decisionOf,
  imagesAsLinks,
  isKnownAction,
  isLearning,
  itemDetails,
  learningRunsOf,
  leadNote,
  listsOf,
  markDecision,
  mergeMessages,
} from '../helpers';

// One chat of the Central de IA: the messages, the buttons of each answer and
// the box to ask. Used by the Central page and by the floating panel.
const props = defineProps({
  // null: a new chat, created on the first question.
  threadId: { type: Number, default: null },
  compact: { type: Boolean, default: false },
  // The agent chosen when the chat opens (a link from another screen).
  initialAgent: { type: String, default: '' },
  // Opens in Conversa por voz (a link from another screen).
  initialVoice: { type: Boolean, default: false },
});
const emit = defineEmits(['thread', 'scheduled']);

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { formatMessage } = useMessageFormatter();

const MAX_LENGTH = 2000;

const agents = ref([]);
const aiReady = ref(true);
const messages = ref([]);
const isLoading = ref(false);
const hasError = ref(false);
const isAsking = ref(false);
const question = ref('');
// '' = Automático: the Central picks the agent by the words of the question.
const agentKind = ref('');
const runningAction = ref('');
const list = ref(null);
// Conversa por voz: talking to the Agente geral instead of typing.
const voiceOn = ref(false);
const voiceTalk = ref(null);
// The lists open, by message and place of the list among its buttons.
const openLists = ref({});

const usableAgents = computed(() =>
  AGENT_KINDS.map(kind => agents.value.find(agent => agent.kind === kind))
    .filter(
      agent =>
        agent?.available &&
        agent.chat !== false &&
        agent.enabled &&
        agent.allowed
    )
    .map(agent => agent.kind)
);
// Only with the Agente geral, on the full screen of the Central.
const canTalk = computed(
  () => !props.compact && usableAgents.value.includes('coordinator')
);
const agentsLoaded = ref(false);
const hasNoAgent = computed(
  () => agentsLoaded.value && usableAgents.value.length === 0
);
const canAsk = computed(
  () =>
    !isAsking.value &&
    !hasNoAgent.value &&
    question.value.trim().length > 0 &&
    question.value.length <= MAX_LENGTH
);
// Examples for each agent the person may ask, besides the Analista (the
// Curador also answers what the Treinador answered).
const AGENT_EXAMPLES = {
  coordinator: ['CRM_AI_TEAM.EXAMPLE_COORDINATOR'],
  qualifier: ['CRM_AI_TEAM.EXAMPLE_QUALIFIER'],
  supervisor: ['CRM_AI_TEAM.EXAMPLE_SUPERVISOR'],
  organizer: ['CRM_AI_TEAM.EXAMPLE_ORGANIZER'],
  builder: ['CRM_AI_TEAM.EXAMPLE_BUILDER'],
  curator: ['CRM_AI_TEAM.EXAMPLE_TRAINER', 'CRM_AI_TEAM.EXAMPLE_CURATOR'],
};
const examples = computed(() => [
  t('CRM_AI_TEAM.EXAMPLE_1'),
  t('CRM_AI_TEAM.EXAMPLE_2'),
  ...(usableAgents.value.includes('prospector')
    ? [t('CRM_AI_TEAM.EXAMPLE_PROSPECTOR')]
    : [t('CRM_AI_TEAM.EXAMPLE_3')]),
  ...Object.keys(AGENT_EXAMPLES)
    .filter(kind => usableAgents.value.includes(kind))
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    .flatMap(kind => AGENT_EXAMPLES[kind].map(key => t(key))),
]);

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const agentName = kind => (agentNameKey(kind) ? t(agentNameKey(kind)) : '');
// Once a proposal is decided, its approve and reject buttons give way to the decision.
const actionsOf = message => {
  const decided = Boolean(decisionOf(message.actions));
  return (message.actions || [])
    .filter(isKnownAction)
    .filter(action => !(decided && DECISION_ACTIONS.includes(action.type)));
};
const listKey = (message, action) =>
  `${message.id}-${(message.actions || []).indexOf(action)}`;
// The lists of a message the person opened.
const openListsOf = message =>
  listsOf(message.actions).filter(
    item => openLists.value[`${message.id}-${item.index}`] && item.items.length
  );
// The proposals of the Criador de agentes the person opened: each field of the
// AI agent, before and after (the instructions line by line).
const openChangesOf = message =>
  (message.actions || []).flatMap((action, index) =>
    action?.type === 'changes' &&
    Array.isArray(action.items) &&
    openLists.value[`${message.id}-${index}`]
      ? [{ ...action, index }]
      : []
  );
const LINE_CLASSES = {
  added: 'bg-n-teal-2 text-n-teal-11',
  removed: 'bg-n-ruby-2 text-n-ruby-11 line-through',
  same: 'text-n-slate-11',
};
const LINE_MARKS = { added: '+', removed: '−', same: ' ' };
const lineClass = line => LINE_CLASSES[line?.op] || LINE_CLASSES.same;
const lineMark = line => LINE_MARKS[line?.op] || ' ';
const TOGGLES = ['list', 'changes'];
// An item with a screen (a conversation, a contact, a funnel) opens it.
const openItem = item => {
  if (item.route)
    router.push(accountScopedRoute(item.route, item.params || {}));
};
const ACTION_ICONS = {
  schedule: 'i-lucide-calendar-clock',
  approve: 'i-lucide-check',
  reject: 'i-lucide-x',
  list: 'i-lucide-list',
  ask: 'i-lucide-sparkles',
  changes: 'i-lucide-file-diff',
};
const actionIcon = action =>
  ACTION_ICONS[action.type] || 'i-lucide-arrow-up-right';
const actionClass = action =>
  action.type === 'reject'
    ? 'bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3'
    : 'bg-n-blue-3 text-n-blue-11 hover:bg-n-blue-4';
const html = content =>
  imagesAsLinks(formatMessage(content || '', false, false));
const decisionText = message => {
  const decision = decisionOf(message.actions);
  return (
    decisionLabel(message.actions, decision) ||
    (decision === 'approved'
      ? t('CRM_AI_TEAM.DECISION.APPROVED')
      : t('CRM_AI_TEAM.DECISION.REJECTED'))
  );
};

// A reading of the Curador de conhecimento: how far it got, or that it ended
// (its result comes as a new message of the Curador).
const learningText = run =>
  run.state === 'running'
    ? t('CRM_AI_TEAM.CURATOR.PROGRESS', {
        read: run.read || 0,
        requested: run.requested || 0,
      })
    : t('CRM_AI_TEAM.CURATOR.DONE');

const scrollToEnd = async () => {
  await nextTick();
  if (list.value) list.value.scrollTop = list.value.scrollHeight;
};

const loadAgents = async () => {
  try {
    const { data } = await AiTeamAgentsAPI.get();
    agents.value = data.payload || [];
    aiReady.value = data.ai_ready !== false;
    // Only an agent the person may ask now.
    if (usableAgents.value.includes(props.initialAgent))
      agentKind.value = props.initialAgent;
    voiceOn.value = props.initialVoice && canTalk.value;
  } catch (error) {
    agents.value = [];
  } finally {
    agentsLoaded.value = true;
  }
};

// Only the latest load may change the screen (switching chats quickly).
let lastLoad = 0;
// The chat just created by the first question: it is already on the screen.
let createdId = null;
// While a reading of the Curador runs, the chat is read again every few
// seconds, until its result arrives.
const POLL_MS = 10000;
let pollTimer = null;
const stopPolling = () => {
  if (pollTimer) clearTimeout(pollTimer);
  pollTimer = null;
};
const refresh = async () => {
  pollTimer = null;
  const id = props.threadId;
  if (!id) return;
  try {
    const { data } = await AiTeamThreadsAPI.show(id);
    if (id !== props.threadId || isAsking.value) return;
    const before = messages.value.length;
    messages.value = (data.messages || []).map(message => {
      const current = messages.value.find(item => item.id === message.id);
      return current ? Object.assign(current, message) : message;
    });
    if (messages.value.length > before) scrollToEnd();
  } catch (error) {
    // Tries again on the next round.
  }
  // eslint-disable-next-line no-use-before-define
  schedulePoll();
};
function schedulePoll() {
  stopPolling();
  if (isLearning(messages.value)) {
    pollTimer = setTimeout(refresh, POLL_MS);
  }
}

const loadThread = async () => {
  lastLoad += 1;
  const request = lastLoad;
  hasError.value = false;
  stopPolling();
  if (props.threadId && props.threadId === createdId) {
    createdId = null;
    return;
  }
  // Another chat: a turn of voice still going belongs to the old one.
  voiceTalk.value?.reset();
  if (!props.threadId) {
    messages.value = [];
    return;
  }
  isLoading.value = true;
  try {
    const { data } = await AiTeamThreadsAPI.show(props.threadId);
    if (request !== lastLoad) return;
    messages.value = data.messages || [];
    scrollToEnd();
    schedulePoll();
  } catch (error) {
    if (request === lastLoad) hasError.value = true;
  } finally {
    if (request === lastLoad) isLoading.value = false;
  }
};

// kind: the agent a button asks (e.g. "Preparar primeiro contato"); else the one chosen.
// Resolves with the answer, which the Conversa por voz reads aloud.
const ask = async (text, kind) => {
  const content = (text ?? question.value).trim();
  if (!content || isAsking.value || hasNoAgent.value) return null;
  isAsking.value = true;
  // Shown at once; the API answers with the saved question and the answer.
  const pending = { id: `pending-${Date.now()}`, role: 'user', content };
  messages.value = [...messages.value, pending];
  question.value = '';
  scrollToEnd();
  const payload = { content, agent_kind: kind || agentKind.value || undefined };
  try {
    const { data } = props.threadId
      ? await AiTeamThreadsAPI.ask(props.threadId, payload)
      : await AiTeamThreadsAPI.create(payload);
    // A new chat: the parent switches to it, which must not reload it.
    if (!props.threadId) createdId = data.id;
    messages.value = mergeMessages(
      messages.value.filter(message => message.id !== pending.id),
      data.messages || []
    );
    emit('thread', data);
    schedulePoll();
    return (
      [...(data.messages || [])]
        .reverse()
        .find(message => message.role === 'assistant') || null
    );
  } catch (error) {
    messages.value = messages.value.filter(m => m.id !== pending.id);
    question.value = content;
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
    return null;
  } finally {
    isAsking.value = false;
    scrollToEnd();
  }
};

const onKeydown = event => {
  if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
    event.preventDefault();
    ask();
  }
};

const decide = async (action, message) => {
  const approve = action.type === 'approve';
  runningAction.value = `${message.id}-${action.type}`;
  try {
    const { data } = approve
      ? await AiTeamActivitiesAPI.approve(action.activity_id)
      : await AiTeamActivitiesAPI.reject(action.activity_id);
    message.actions = markDecision(
      message.actions,
      action.activity_id,
      data.status
    );
    // The Criador de agentes gives the screen of the AI agent it created or changed.
    const link = data.result?.link;
    if (approve && isKnownAction(link))
      message.actions = [...message.actions, link];
    // The Curador de conhecimento started the reading: its progress shows here.
    if (approve && data.result?.run_id)
      message.actions = addLearningRun(message.actions, data.result.run_id);
    schedulePoll();
    const created = data.result?.created ?? 0;
    // The agent says what was done (e.g. "8 primeiros contatos na fila").
    const notice = data.result?.notice;
    useAlert(
      approve
        ? notice ||
            t(
              'CRM_AI_TEAM.DECISION.APPROVED_ALERT',
              { count: created },
              created
            )
        : t('CRM_AI_TEAM.DECISION.REJECTED_ALERT')
    );
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.DECISION.ERROR')));
  } finally {
    runningAction.value = '';
  }
};

const runAction = async (action, message) => {
  if (action.type === 'link') {
    router.push(
      accountScopedRoute(action.route, action.params || {}, action.query)
    );
    return;
  }
  if (TOGGLES.includes(action.type)) {
    const key = listKey(message, action);
    openLists.value = { ...openLists.value, [key]: !openLists.value[key] };
    return;
  }
  if (DECISION_ACTIONS.includes(action.type)) {
    await decide(action, message);
    return;
  }
  if (action.type === 'ask') {
    await ask(action.prompt, action.agent_kind);
    return;
  }
  const key = `${message.id}-${action.type}`;
  runningAction.value = key;
  try {
    const { data } = await AiTeamSchedulesAPI.create({
      agent_kind: action.agent_kind,
      prompt: action.prompt,
      hour: action.hour,
      thread_id: props.threadId || undefined,
    });
    useAlert(t('CRM_AI_TEAM.ACTIONS.SCHEDULED', { hour: data.hour }));
    emit('scheduled', data);
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.ACTIONS.SCHEDULE_ERROR')));
  } finally {
    runningAction.value = '';
  }
};

watch(() => props.threadId, loadThread);

onMounted(() => {
  loadAgents();
  loadThread();
});
onBeforeUnmount(stopPolling);
</script>

<template>
  <div class="flex flex-col h-full min-h-0 min-w-0" data-testid="ai-team-chat">
    <div
      ref="list"
      class="flex flex-col flex-1 min-h-0 gap-3 overflow-y-auto"
      :class="compact ? 'p-3' : 'p-4'"
    >
      <div v-if="isLoading" class="flex justify-center py-6">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-start gap-2 text-sm text-n-ruby-11"
      >
        {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
        <Button
          size="sm"
          variant="faded"
          color="slate"
          :label="t('CRM_AI_TEAM.RETRY')"
          @click="loadThread"
        />
      </div>
      <template v-else>
        <div
          v-if="!messages.length"
          class="flex flex-col gap-3 text-sm text-n-slate-11"
          data-testid="ai-team-welcome"
        >
          <p class="m-0 text-n-slate-12">{{ t('CRM_AI_TEAM.WELCOME') }}</p>
          <p
            v-if="hasNoAgent"
            class="m-0 p-3 rounded-lg bg-n-amber-2 text-n-amber-11"
            data-testid="ai-team-no-agents"
          >
            {{ t('CRM_AI_TEAM.NO_AGENTS') }}
          </p>
          <template v-else>
            <p class="m-0">{{ t('CRM_AI_TEAM.EXAMPLES') }}</p>
            <div class="flex flex-col items-start gap-2">
              <button
                v-for="example in examples"
                :key="example"
                type="button"
                class="max-w-full px-3 py-1.5 text-start break-words rounded-lg border border-n-weak bg-n-solid-2 text-n-slate-12 hover:bg-n-alpha-2"
                :disabled="isAsking"
                @click="ask(example)"
              >
                {{ example }}
              </button>
            </div>
          </template>
          <p class="m-0 text-xs">{{ t('CRM_AI_TEAM.NOTE_HINT') }}</p>
        </div>
        <div
          v-for="message in messages"
          :key="message.id"
          class="flex flex-col min-w-0 gap-1"
          :class="message.role === 'user' ? 'items-end' : 'items-start'"
          :data-testid="`ai-team-message-${message.role}`"
        >
          <span
            v-if="message.role !== 'user' && agentName(message.agent_kind)"
            class="text-xs text-n-slate-11"
          >
            {{ agentName(message.agent_kind) }}
            <template v-if="message.status === 'blocked'">
              · {{ t('CRM_AI_TEAM.ANSWER_LIMITED') }}
            </template>
          </span>
          <div
            class="max-w-[92%] min-w-0 px-3 py-2 text-sm break-words rounded-xl [&_p]:m-0 [&_p+p]:mt-2 [&_ul]:my-1 [&_ul]:ps-4 [&_ul]:list-disc [&_ol]:my-1 [&_ol]:ps-4 [&_ol]:list-decimal"
            :class="
              message.role === 'user'
                ? 'bg-n-brand text-white'
                : message.status === 'error'
                  ? 'bg-n-ruby-2 text-n-ruby-11'
                  : 'bg-n-solid-2 text-n-slate-12 outline outline-1 outline-n-weak'
            "
          >
            <div v-dompurify-html="html(message.content)" />
          </div>
          <p
            v-if="decisionOf(message.actions)"
            class="m-0 flex items-center gap-1.5 text-xs text-n-slate-11"
            :data-testid="`ai-team-decision-${decisionOf(message.actions)}`"
          >
            <span
              class="size-3.5 shrink-0"
              :class="
                decisionOf(message.actions) === 'approved'
                  ? 'i-lucide-circle-check text-n-teal-11'
                  : 'i-lucide-circle-x'
              "
              aria-hidden="true"
            />
            <span class="min-w-0 break-words">
              {{ decisionText(message) }}
            </span>
          </p>
          <p
            v-for="run in learningRunsOf(message.actions)"
            :key="`learning-${run.run_id}`"
            role="status"
            class="m-0 flex items-center gap-1.5 text-xs text-n-slate-11"
            :data-testid="`ai-team-learning-${run.state}`"
          >
            <Spinner
              v-if="run.state === 'running'"
              :size="14"
              class="shrink-0"
            />
            <span
              v-else
              class="size-3.5 shrink-0 i-lucide-circle-check text-n-teal-11"
              aria-hidden="true"
            />
            <span class="min-w-0 break-words">{{ learningText(run) }}</span>
          </p>
          <div
            v-if="actionsOf(message).length"
            class="flex flex-wrap max-w-full gap-2"
          >
            <button
              v-for="action in actionsOf(message)"
              :key="`${action.type}-${action.label}`"
              type="button"
              class="flex items-center max-w-full gap-1.5 px-2.5 py-1 text-sm text-start break-words rounded-lg disabled:opacity-60"
              :class="actionClass(action)"
              :disabled="
                Boolean(runningAction) &&
                runningAction.startsWith(`${message.id}-`)
              "
              :aria-expanded="
                TOGGLES.includes(action.type)
                  ? Boolean(openLists[listKey(message, action)])
                  : null
              "
              :data-testid="`ai-team-action-${action.type}`"
              @click="runAction(action, message)"
            >
              <Spinner
                v-if="runningAction === `${message.id}-${action.type}`"
                :size="14"
                class="shrink-0"
              />
              <span
                v-else
                class="size-3.5 shrink-0"
                :class="actionIcon(action)"
                aria-hidden="true"
              />
              <span class="min-w-0">{{ action.label }}</span>
            </button>
          </div>
          <ul
            v-for="shown in openListsOf(message)"
            :key="`list-${shown.index}`"
            class="flex flex-col w-full max-w-[92%] min-w-0 gap-1 p-0 m-0 list-none rounded-xl outline outline-1 outline-n-weak bg-n-solid-1 divide-y divide-n-weak"
            :aria-label="shown.label"
            data-testid="ai-team-lead-list"
          >
            <li
              v-for="(item, index) in shown.items"
              :key="`${item.phone || item.name}-${index}`"
              class="min-w-0"
            >
              <component
                :is="item.route ? 'button' : 'div'"
                :type="item.route ? 'button' : undefined"
                class="flex flex-col w-full min-w-0 px-3 py-2 text-sm text-start"
                :class="{ 'hover:bg-n-alpha-2 rounded-xl': item.route }"
                :data-testid="item.route ? 'ai-team-list-item' : undefined"
                @click="openItem(item)"
              >
                <span class="font-medium break-words text-n-slate-12">
                  {{ item.name }}
                </span>
                <span
                  v-if="leadNote(item)"
                  class="text-xs break-words text-n-slate-12 [overflow-wrap:anywhere]"
                  data-testid="ai-team-lead-note"
                >
                  {{ leadNote(item) }}
                </span>
                <span
                  v-if="itemDetails(item)"
                  class="text-xs break-words text-n-slate-11 [overflow-wrap:anywhere]"
                >
                  {{ itemDetails(item) }}
                </span>
              </component>
            </li>
          </ul>
          <dl
            v-for="shown in openChangesOf(message)"
            :key="`changes-${shown.index}`"
            class="flex flex-col w-full max-w-[92%] min-w-0 p-0 m-0 rounded-xl outline outline-1 outline-n-weak bg-n-solid-1 divide-y divide-n-weak"
            :aria-label="shown.label"
            data-testid="ai-team-changes"
          >
            <div
              v-if="!shown.items.length"
              class="px-3 py-2 text-sm text-n-slate-11"
            >
              {{ t('CRM_AI_TEAM.CHANGES.EMPTY') }}
            </div>
            <div
              v-for="item in shown.items"
              :key="item.field"
              class="flex flex-col min-w-0 gap-1 px-3 py-2 text-sm"
              data-testid="ai-team-change"
            >
              <dt class="font-medium break-words text-n-slate-12">
                {{ item.label }}
              </dt>
              <dd
                v-if="Array.isArray(item.lines)"
                class="flex flex-col min-w-0 m-0 overflow-hidden text-xs rounded-lg"
              >
                <span
                  v-for="(line, index) in item.lines"
                  :key="`${item.field}-${index}`"
                  class="flex min-w-0 gap-1.5 px-2 py-0.5 break-words [overflow-wrap:anywhere]"
                  :class="lineClass(line)"
                  :data-testid="`ai-team-line-${line.op}`"
                >
                  <span class="shrink-0" aria-hidden="true">
                    {{ lineMark(line) }}
                  </span>
                  <span class="min-w-0 whitespace-pre-wrap">{{
                    line.text || ' '
                  }}</span>
                </span>
              </dd>
              <template v-else>
                <dd
                  v-if="item.before"
                  class="flex flex-wrap min-w-0 m-0 text-xs break-words gap-x-1 text-n-slate-11 [overflow-wrap:anywhere]"
                >
                  <span class="font-medium">
                    {{ t('CRM_AI_TEAM.CHANGES.BEFORE') }}
                  </span>
                  <span class="line-through whitespace-pre-wrap">{{
                    item.before
                  }}</span>
                </dd>
                <dd
                  class="flex flex-wrap min-w-0 m-0 text-xs break-words gap-x-1 text-n-slate-12 [overflow-wrap:anywhere]"
                >
                  <span v-if="item.before" class="font-medium">
                    {{ t('CRM_AI_TEAM.CHANGES.AFTER') }}
                  </span>
                  <span class="whitespace-pre-wrap">{{
                    item.after || '—'
                  }}</span>
                </dd>
              </template>
            </div>
          </dl>
        </div>
        <div
          v-if="isAsking"
          class="flex items-center gap-2 text-sm text-n-slate-11"
          data-testid="ai-team-thinking"
        >
          <Spinner :size="16" />
          {{ t('CRM_AI_TEAM.THINKING') }}
        </div>
      </template>
    </div>

    <div
      class="flex flex-col gap-2 border-t border-n-weak"
      :class="compact ? 'p-3' : 'p-4'"
    >
      <p
        v-if="!aiReady"
        class="m-0 text-xs text-n-amber-11"
        data-testid="ai-team-not-ready"
      >
        {{ t('CRM_AI_TEAM.AI_NOT_READY') }}
      </p>
      <Button
        v-if="canTalk"
        class="self-start"
        :label="
          voiceOn ? t('CRM_AI_TEAM.VOICE.TYPE') : t('CRM_AI_TEAM.VOICE.OPEN')
        "
        :icon="voiceOn ? 'i-lucide-keyboard' : 'i-lucide-mic'"
        variant="faded"
        color="slate"
        size="xs"
        type="button"
        data-testid="ai-voice-toggle"
        @click="voiceOn = !voiceOn"
      />
      <AiTeamVoiceTalk
        v-if="voiceOn && canTalk"
        ref="voiceTalk"
        :send="text => ask(text, 'coordinator')"
        :busy="isAsking"
      />
      <div
        v-if="!voiceOn && usableAgents.length > 1"
        class="flex flex-wrap gap-1.5"
        role="radiogroup"
        :aria-label="t('CRM_AI_TEAM.AGENT')"
      >
        <button
          v-for="kind in ['', ...usableAgents]"
          :key="kind || 'auto'"
          type="button"
          role="radio"
          :aria-checked="agentKind === kind"
          :title="kind ? '' : t('CRM_AI_TEAM.AUTO_HELP')"
          class="px-2.5 py-1 text-xs rounded-full border"
          :class="
            agentKind === kind
              ? 'border-n-brand bg-n-brand/10 text-n-blue-11'
              : 'border-n-weak text-n-slate-11 hover:text-n-slate-12'
          "
          @click="agentKind = kind"
        >
          {{ kind ? agentName(kind) : t('CRM_AI_TEAM.AUTO') }}
        </button>
      </div>
      <div v-if="!voiceOn" class="flex items-end gap-2">
        <textarea
          v-model="question"
          rows="2"
          :maxlength="MAX_LENGTH"
          :disabled="hasNoAgent"
          :placeholder="t('CRM_AI_TEAM.PLACEHOLDER')"
          :aria-label="t('CRM_AI_TEAM.PLACEHOLDER')"
          class="flex-1 min-w-0 !mb-0 px-3 py-2 text-sm resize-none rounded-lg border border-n-weak bg-n-solid-1 text-n-slate-12 placeholder:text-n-slate-10 focus:outline-none focus:border-n-brand"
          data-testid="ai-team-input"
          @keydown="onKeydown"
        />
        <Button
          icon="i-lucide-send-horizontal"
          :aria-label="t('CRM_AI_TEAM.SEND')"
          :title="t('CRM_AI_TEAM.SEND')"
          :disabled="!canAsk"
          :is-loading="isAsking"
          data-testid="ai-team-send"
          @click="ask()"
        />
      </div>
    </div>
  </div>
</template>
