import { computed, ref, toValue } from 'vue';
import { useIntervalFn } from '@vueuse/core';

const MINUTE = 60;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
// The same hour of Whatsapp::ServiceWindow::State::ENDING_SOON
export const ENDING_SOON_SECONDS = HOUR;

/**
 * The window is open and closes within the next hour, by the end the server sent.
 *
 * @param {{ expires_at: number }} [messagingWindow]
 */
export const isWindowEndingSoon = messagingWindow => {
  const secondsLeft = (messagingWindow?.expires_at || 0) - Date.now() / 1000;
  return secondsLeft > 0 && secondsLeft <= ENDING_SOON_SECONDS;
};

/**
 * The WhatsApp service window of a conversation, counting down on the screen.
 * The server calculates the window and sends its end (Unix seconds); here only
 * the clock moves, so the badge changes by itself when the time is over.
 *
 * @param {import('vue').MaybeRefOrGetter<Object>} conversation
 */
export const useMessagingWindow = conversation => {
  const now = ref(Date.now());
  useIntervalFn(() => {
    now.value = Date.now();
  }, 1000);

  const messagingWindow = computed(
    () => toValue(conversation).messaging_window
  );
  const secondsUntil = time => (time ? time - Math.floor(now.value / 1000) : 0);

  const secondsLeft = computed(() =>
    secondsUntil(messagingWindow.value?.expires_at)
  );
  const status = computed(() => {
    const current = messagingWindow.value?.status;
    return current === 'open' && secondsLeft.value <= 0 ? 'expired' : current;
  });

  const adSecondsLeft = computed(() =>
    secondsUntil(messagingWindow.value?.free_entry_point?.expires_at)
  );
  const adStatus = computed(() => {
    const current = messagingWindow.value?.free_entry_point?.status;
    return current === 'active' && adSecondsLeft.value <= 0
      ? 'expired'
      : current;
  });

  return { messagingWindow, status, secondsLeft, adStatus, adSecondsLeft };
};

/**
 * @param {number} seconds
 * @returns {{ key: string, values: Object }} text key of MESSAGING_WINDOW.DURATION
 */
export const durationParts = seconds => {
  const days = Math.floor(seconds / DAY);
  const hours = Math.floor((seconds % DAY) / HOUR);
  const minutes = Math.floor((seconds % HOUR) / MINUTE);

  if (days) return { key: 'DAYS', values: { days, hours } };
  if (hours) return { key: 'HOURS', values: { hours, minutes } };
  if (minutes) return { key: 'MINUTES', values: { minutes } };
  return { key: 'LESS_THAN_MINUTE', values: {} };
};

/**
 * One unit only, for the badge: "23 h", "45 min".
 *
 * @param {number} seconds
 * @returns {{ key: string, values: Object }} text key of MESSAGING_WINDOW.SHORT_DURATION
 */
export const shortDurationParts = seconds => {
  const hours = Math.floor(seconds / HOUR);
  const minutes = Math.floor(seconds / MINUTE);

  if (hours) return { key: 'HOURS', values: { hours } };
  if (minutes) return { key: 'MINUTES', values: { minutes } };
  return { key: 'LESS_THAN_MINUTE', values: {} };
};
