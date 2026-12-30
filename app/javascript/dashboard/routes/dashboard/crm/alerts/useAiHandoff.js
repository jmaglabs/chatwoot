import { computed, ref, watch } from 'vue';
import { useEmitter } from 'dashboard/composables/emitter';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useMapGetter } from 'dashboard/composables/store';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { canManageAttendance } from 'dashboard/helper/replyRule';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';

// The icon in the header and the strip above the editor ask for the same
// conversation at the same moment: one request answers both. Only at the same
// moment: an event that arrives later may tell of something the request on its
// way did not see, so it asks again.
let current = null;
const fetchHandoff = id => {
  if (current?.id === id) return current.promise;
  const request = {
    id,
    promise: CrmAiAgentsAPI.getHandoffs({ conversation_id: id }).then(
      ({ data }) => (data.payload || [])[0] || null
    ),
  };
  current = request;
  queueMicrotask(() => {
    if (current === request) current = null;
  });
  return request.promise;
};

// The AI handoff that keeps the AI quiet in a conversation (null when it
// answers, the account has no AI agents or the person cannot see the alerts of
// the inbox), always as the server has it now.
//   conversationId: a getter with the number shown to people; null asks nothing
//   isReady: the server answered for the conversation on screen
export function useAiHandoff(conversationId) {
  const { can } = usePolicy();
  const { partOf } = useAttendanceWindows();
  const getConversationById = useMapGetter('getConversationById');
  const handoff = ref(null);
  const isReady = ref(false);
  let lastRequest = 0;

  const load = async () => {
    lastRequest += 1;
    const request = lastRequest;
    const id = conversationId();
    let found = null;
    try {
      if (id) found = await fetchHandoff(id);
    } catch (error) {
      found = null;
    }
    if (request !== lastRequest) return;
    handoff.value = found;
    isReady.value = true;
  };

  const question = computed(() => handoff.value?.pending_question || '');
  // Only an explicit "no" from the server lets it go back without a text.
  const hasDoubt = computed(() => handoff.value?.needs_guidance !== false);
  // Giving it back passes the conversation to the AI. The server says when it can
  // no longer go back: a person opened it ("Conversa nova nasce pendente").
  const isTaken = computed(() => handoff.value?.can_give_back === false);
  // With "Só o atribuído responde", only the responsible person and
  // administrators give back the conversation of a person.
  const mayLeave = () => {
    const chat = getConversationById.value?.(Number(conversationId()));
    return canManageAttendance(partOf(chat));
  };
  const canGiveBack = computed(
    () =>
      Boolean(handoff.value) &&
      can('conversation_assign') &&
      !isTaken.value &&
      mayLeave()
  );
  // What GiveBackFlow works on.
  const target = () => ({
    kind: 'handoff',
    id: handoff.value.id,
    conversationId: handoff.value.conversation_id,
    question: question.value,
    summary: handoff.value.summary || '',
  });

  watch(
    conversationId,
    () => {
      // The alert of the conversation before never answers for this one.
      handoff.value = null;
      isReady.value = false;
      load();
    },
    { immediate: true }
  );
  useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, data => {
    const id = data?.handoff?.conversation_id;
    if (!id || String(id) === String(conversationId())) load();
  });
  // A case the AI opens (or that gets its answer) changes whether it has a doubt.
  useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, load);
  useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);

  return {
    handoff,
    isReady,
    question,
    hasDoubt,
    isTaken,
    canGiveBack,
    target,
    load,
  };
}
