import { ref, watch } from 'vue';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';

/**
 * How many times each template of the inbox was sent by people. Without an
 * answer the list still opens, in alphabetical order.
 *
 * @param {import('vue').Ref<number>} inboxId
 */
export function useTemplateUsage(inboxId) {
  const usage = ref([]);
  const isLoading = ref(false);
  let lastRequest = 0;

  const load = async id => {
    lastRequest += 1;
    const request = lastRequest;
    usage.value = [];
    isLoading.value = Boolean(id);
    if (!id) return;

    let payload = [];
    try {
      ({
        data: { payload },
      } = await WhatsappTemplatesAPI.getUsage(id));
    } catch {
      // The order is a help, not a reason to keep the person waiting.
    }
    if (request !== lastRequest) return;
    usage.value = Array.isArray(payload) ? payload : [];
    isLoading.value = false;
  };

  watch(inboxId, load, { immediate: true });

  return { usage, isLoading };
}
