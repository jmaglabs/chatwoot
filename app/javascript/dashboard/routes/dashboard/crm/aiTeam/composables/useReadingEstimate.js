import { onBeforeUnmount, ref } from 'vue';

// How many conversations a paid reading would take and what it costs, asked
// again as the person changes the fields: the last request wins. With pollMs,
// while the answer says a reading is running, it is asked again without
// touching the screen (quiet), so the progress moves.
export const useReadingEstimate = (request, { pollMs = 0 } = {}) => {
  const data = ref(null);
  const isLoading = ref(false);
  // The error of the last request (null: it went well).
  const error = ref(null);
  let last = 0;
  let timer = null;

  // Forgets the request on its way: its numbers are not of these fields.
  const stop = () => {
    last += 1;
    if (timer) clearTimeout(timer);
    timer = null;
    isLoading.value = false;
  };

  const load = async ({ quiet = false } = {}) => {
    stop();
    const current = last;
    const again = () => {
      timer = setTimeout(() => load({ quiet: true }), pollMs);
    };
    if (!quiet) {
      isLoading.value = true;
      error.value = null;
    }
    try {
      const { data: payload } = await request();
      if (current !== last) return;
      data.value = payload;
      if (pollMs && payload.running) again();
    } catch (failure) {
      if (current !== last) return;
      // One failed progress check must not leave the screen on "reading" forever.
      if (!quiet) error.value = failure;
      else if (pollMs) again();
    } finally {
      if (current === last) isLoading.value = false;
    }
  };

  // The fields changed: what is on the screen is no longer theirs.
  const wait = () => {
    stop();
    isLoading.value = true;
  };

  onBeforeUnmount(stop);
  return { data, isLoading, error, load, wait, stop };
};
