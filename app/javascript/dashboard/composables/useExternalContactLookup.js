import { ref, watch, unref } from 'vue';
import ExternalContactLookupAPI from 'dashboard/api/integrations/externalContactLookup';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';

/**
 * Asks the account's external system who the contact of the open conversation is.
 *
 * - Runs when the conversation opens and again when the contact's phone, e-mail or
 *   identifier changes.
 * - Switching conversations cancels the request in flight and clears the old answer, so
 *   the panel never shows the data of another contact.
 * - `refresh()` skips the 5 minute server cache ("Atualizar" / "Tentar novamente").
 *
 * @param {{ conversationId: import('vue').Ref, enabled: import('vue').Ref<boolean>, contactKey?: import('vue').Ref<string> }} options
 */
export function useExternalContactLookup({
  conversationId,
  enabled,
  contactKey,
}) {
  // idle | loading | found | not_found | error | no_data
  const status = ref('idle');
  const result = ref(null);
  const errorCode = ref('');
  // Kept between conversations to avoid the section title blinking.
  const systemName = ref('');
  const { run, abort, isPending } = useAbortableRequest();

  const reset = () => {
    status.value = 'idle';
    result.value = null;
    errorCode.value = '';
  };

  const load = async ({ refresh = false } = {}) => {
    const requestedId = unref(conversationId);
    if (!unref(enabled) || !requestedId) {
      abort();
      reset();
      return;
    }

    status.value = 'loading';
    errorCode.value = '';
    if (!refresh) result.value = null;

    try {
      const response = await run(signal =>
        ExternalContactLookupAPI.lookup(requestedId, { refresh, signal })
      );
      // Superseded by a newer request, or the user moved to another conversation.
      if (!response || String(unref(conversationId)) !== String(requestedId))
        return;

      const { data } = response;
      if (String(data.conversation_id) !== String(requestedId)) return;

      if (data.system_name) systemName.value = data.system_name;
      result.value = data;
      status.value = data.status;
      errorCode.value = data.error_code || '';
    } catch (error) {
      if (String(unref(conversationId)) !== String(requestedId)) return;

      result.value = null;
      if (error?.response?.status === 404) {
        // Integration turned off (or encryption keys missing) since the page loaded.
        status.value = 'idle';
        return;
      }
      status.value = 'error';
      errorCode.value = 'request_failed';
    }
  };

  const refresh = () => load({ refresh: true });

  watch(
    () => [unref(conversationId), unref(enabled), unref(contactKey)],
    () => load(),
    { immediate: true }
  );

  return {
    status,
    result,
    errorCode,
    systemName,
    isPending,
    refresh,
    load,
  };
}
