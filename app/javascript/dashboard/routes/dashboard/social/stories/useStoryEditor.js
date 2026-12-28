import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import { errorText } from '../../instagramComments/errors';

// What a story and an automatic story share: the networks, what is typed and
// whether it was saved.
//   read(id): the form of one that exists, or of a new one without the id.
//             It gets the timezone of the account too.
//   write(id, form, how): keeps it.
export function useStoryEditor({ read, write, loadErrorText }) {
  const { t } = useI18n();
  const { run } = useAbortableRequest();

  const connections = ref([]);
  const timezone = ref('UTC');
  const form = ref(null); // null until it is known
  const isLoading = ref(true);
  const loadError = ref('');
  const isSaving = ref(false);
  const saveError = ref('');
  const saved = ref('');
  let currentId = null;

  const snapshot = computed(() => JSON.stringify(form.value));
  const isDirty = computed(
    () =>
      !isLoading.value && Boolean(form.value) && snapshot.value !== saved.value
  );
  const chosen = computed(() =>
    connections.value.filter(({ id }) => form.value?.inboxIds.includes(id))
  );
  const isBlocked = computed(() =>
    chosen.value.some(({ can_publish: canPublish }) => canPublish === false)
  );
  const usesInstagram = computed(() =>
    chosen.value.some(({ network }) => network === 'instagram')
  );

  const load = async id => {
    currentId = id;
    form.value = null;
    isLoading.value = true;
    loadError.value = '';
    saveError.value = '';
    try {
      const response = await run(() => SocialConnectionsAPI.get());
      if (!response) return;
      connections.value = response.data.payload;
      timezone.value = response.data.meta.timezone;
      const ready = connections.value
        .filter(({ can_publish: canPublish }) => canPublish !== false)
        .map(({ id: inboxId }) => inboxId);
      const contents = await run(() =>
        read(id, { inboxIds: ready, timezone: timezone.value })
      );
      if (!contents) return;
      form.value = contents;
      saved.value = snapshot.value;
    } catch (error) {
      loadError.value = errorText(error, loadErrorText);
    }
    isLoading.value = false;
  };

  // After a login: what was typed stays.
  const reloadConnections = async () => {
    const { data } = await SocialConnectionsAPI.get();
    connections.value = data.payload;
  };

  // Gives the answer of write, or null when it was not kept.
  const save = async how => {
    if (isSaving.value) return null;
    isSaving.value = true;
    saveError.value = '';
    try {
      const response = await write(currentId, form.value, how);
      saved.value = snapshot.value;
      return response;
    } catch (error) {
      saveError.value = errorText(error, t('SOCIAL_MEDIA.COMPOSE.SAVE_ERROR'));
      return null;
    } finally {
      isSaving.value = false;
    }
  };

  return {
    connections,
    timezone,
    form,
    chosen,
    isBlocked,
    usesInstagram,
    isDirty,
    isLoading,
    loadError,
    isSaving,
    saveError,
    load,
    reloadConnections,
    save,
  };
}
