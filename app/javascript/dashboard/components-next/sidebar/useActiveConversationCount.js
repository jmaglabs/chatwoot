import { watch } from 'vue';
import { useStore } from 'vuex';
import { useDocumentVisibility } from '@vueuse/core';
import { debounce } from '@chatwoot/utils';
import { useMapGetter } from 'dashboard/composables/store';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';

// Realtime events arrive in bursts: the first asks at once, the rest wait until
// they settle (or ten seconds, while they do not).
const REFRESH_WAIT_MS = 2000;
const REFRESH_MAX_WAIT_MS = 10000;

// How many conversations are open or pending, kept up to date for the menu.
export function useActiveConversationCount(accountId) {
  const store = useStore();
  const count = useMapGetter('conversationActiveCount/getCount');
  const visibility = useDocumentVisibility();
  let isOutdated = false;

  const fetchCount = () => {
    if (accountId.value) store.dispatch('conversationActiveCount/fetch');
  };
  const refreshCount = debounce(
    fetchCount,
    REFRESH_WAIT_MS,
    false,
    REFRESH_MAX_WAIT_MS
  );
  // A hidden tab asks once, when the person comes back to it.
  const onChange = () => {
    if (visibility.value === 'hidden') {
      isOutdated = true;
      return;
    }
    refreshCount();
  };

  watch(accountId, fetchCount, { immediate: true });
  watch(visibility, value => {
    if (value !== 'visible' || !isOutdated) return;
    isOutdated = false;
    refreshCount();
  });
  // The socket says a conversation arrived or changed, or came back after a gap.
  useEmitter('fetch_conversation_stats', onChange);
  useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, onChange);

  return count;
}
