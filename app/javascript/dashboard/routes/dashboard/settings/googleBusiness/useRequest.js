import { ref } from 'vue';

// One request at a time, with the text of what went wrong. `busy` is the name
// of the one that is running.
export function useRequest(fallbackError) {
  const busy = ref('');
  const error = ref('');

  // Whether the action worked.
  const request = async (name, action) => {
    if (busy.value) return false;
    busy.value = name;
    error.value = '';
    try {
      await action();
      return true;
    } catch (e) {
      error.value = e?.response?.data?.message || fallbackError();
      return false;
    } finally {
      busy.value = '';
    }
  };

  return { busy, error, request };
}
