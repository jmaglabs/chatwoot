import { computed, ref } from 'vue';
import MetaCapiAPI from 'dashboard/api/metaCapi';

// The Instagram login of the account that also reads the ad costs. Nothing for
// an account without the ads module or that reads them with a pasted token.
export function useInstagramAds() {
  const ads = ref(null);

  const login = computed(() => ads.value?.login || null);
  const loginOf = inbox =>
    login.value?.inbox_id === inbox.id ? login.value : null;
  const isBlocked = inbox =>
    ['missing', 'expired'].includes(loginOf(inbox)?.status);

  // What is on the screen stays there after a failure.
  const load = async () => {
    try {
      const { data } = await MetaCapiAPI.getSettings();
      ads.value = data.ads;
    } catch {
      // The connection itself does not depend on the ads.
    }
  };

  return { ads, loginOf, isBlocked, load };
}
