import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { errorText } from '../instagramComments/errors';
import { clockIn } from './calendar';

const HOUR = 3600;
const CAPTION_LIMITS = { instagram: 2200, facebook: 63206 };

const now = () => Date.now() / 1000;
// The next full hour that is at least half an hour away.
const nextHour = timezone =>
  `${clockIn(now() + 1.5 * HOUR, timezone).slice(0, 13)}:00`;

const emptyForm = () => ({
  inboxIds: [],
  files: [],
  caption: '',
  link: '',
  imageFormat: 'original',
  isScheduled: false,
  scheduledAt: '',
});

// What is written in "Nova publicação", or in one that is not out yet.
export function usePostForm() {
  const { t } = useI18n();
  const { run } = useAbortableRequest();

  const connections = ref([]);
  const timezone = ref('UTC');
  const form = ref(emptyForm());
  const isEditable = ref(true);
  const isLoading = ref(true);
  const loadError = ref('');
  const isSaving = ref(false);
  const saveError = ref('');
  let publicationId = null;
  let requestId = '';

  const chosen = computed(() =>
    connections.value.filter(({ id }) => form.value.inboxIds.includes(id))
  );
  const goesTo = network => chosen.value.some(item => item.network === network);
  const allowsLink = computed(
    () => goesTo('facebook') && !goesTo('instagram') && !form.value.files.length
  );
  const captionLimit = computed(
    () => CAPTION_LIMITS[goesTo('instagram') ? 'instagram' : 'facebook']
  );
  const isBlocked = computed(() =>
    chosen.value.some(({ can_publish: canPublish }) => canPublish === false)
  );

  const contents = computed(() => ({
    inbox_ids: form.value.inboxIds,
    file_ids: form.value.files.map(({ id }) => id),
    caption: form.value.caption,
    link: allowsLink.value ? form.value.link.trim() : '',
    image_format: form.value.imageFormat,
  }));
  const snapshot = computed(() =>
    JSON.stringify([
      contents.value,
      form.value.link,
      form.value.isScheduled && form.value.scheduledAt,
    ])
  );
  const saved = ref('');
  const isDirty = computed(
    () => !isLoading.value && snapshot.value !== saved.value
  );

  const fill = publication => {
    const { targets, files, scheduled_at: time } = publication;
    const isAhead = publication.status === 'scheduled' && time > now();
    form.value = {
      inboxIds: targets.map(({ inbox_id: id }) => id),
      files,
      caption: publication.caption || '',
      link: publication.link || '',
      imageFormat: publication.image_format,
      isScheduled: isAhead,
      scheduledAt: isAhead
        ? clockIn(time, timezone.value)
        : nextHour(timezone.value),
    };
  };

  // Without an id, a new one.
  const load = async id => {
    publicationId = id;
    requestId = globalThis.crypto?.randomUUID?.();
    isLoading.value = true;
    loadError.value = '';
    saveError.value = '';
    try {
      const responses = await run(() =>
        Promise.all([
          SocialConnectionsAPI.get(),
          id && SocialPublicationsAPI.show(id),
        ])
      );
      if (!responses) return;
      const [{ data }, publication] = responses;
      connections.value = data.payload;
      timezone.value = data.meta.timezone;
      isEditable.value = !publication || publication.data.payload.editable;
      if (publication) fill(publication.data.payload);
      else
        form.value = {
          ...emptyForm(),
          inboxIds: connections.value
            .filter(({ can_publish: canPublish }) => canPublish !== false)
            .map(({ id: inboxId }) => inboxId),
          scheduledAt: nextHour(timezone.value),
        };
      saved.value = snapshot.value;
    } catch (error) {
      loadError.value = errorText(error, t('SOCIAL_MEDIA.COMPOSE.LOAD_ERROR'));
    }
    isLoading.value = false;
  };

  // After a login: what was written stays.
  const reloadConnections = async () => {
    const { data } = await SocialConnectionsAPI.get();
    connections.value = data.payload;
  };

  // send: 'draft', 'schedule' or 'now'. Gives the post as it was kept.
  const save = async send => {
    if (isSaving.value) return null;
    isSaving.value = true;
    saveError.value = '';
    const params = {
      ...contents.value,
      send,
      scheduled_at: send === 'schedule' ? form.value.scheduledAt : undefined,
    };
    try {
      const { data } = await (publicationId
        ? SocialPublicationsAPI.update(publicationId, params)
        : SocialPublicationsAPI.create({ ...params, request_id: requestId }));
      saved.value = snapshot.value;
      return data.payload;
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
    allowsLink,
    captionLimit,
    isBlocked,
    isEditable,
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
