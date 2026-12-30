import { computed, ref } from 'vue';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

// The Google logins of the account with their profiles, for the pages that show them.
export function useGoogleConnections() {
  const settings = ref(null);
  const isLoading = ref(false);
  const loadFailed = ref(false);

  const connections = computed(() => settings.value?.connections || []);

  // What is on the screen stays there meanwhile, and after a failure.
  const load = async () => {
    if (isLoading.value) return;
    isLoading.value = true;
    loadFailed.value = false;
    try {
      const { data } = await GoogleBusinessAPI.getSettings();
      settings.value = data;
    } catch {
      loadFailed.value = true;
    } finally {
      isLoading.value = false;
    }
  };

  return { settings, connections, isLoading, loadFailed, load };
}
