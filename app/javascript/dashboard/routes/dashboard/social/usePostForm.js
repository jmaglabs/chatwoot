import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { errorText } from '../instagramComments/errors';
import { clockIn, nextHourIn } from './calendar';
import { emptyGooglePost } from './googlePost';
import { isTooLate } from './sentBefore';

const GOOGLE = 'google';
const CAPTION_LIMITS = { google: 1500, instagram: 2200, facebook: 63206 };

const now = () => Date.now() / 1000;

// The profiles of Google Business are not inboxes, and may have the same id.
const googleId = id => `google-${id}`;
const connectionsOf = (data, onlyGoogle) => [
  ...(onlyGoogle ? [] : data.payload),
  ...(data.google_profiles || []).map(profile => ({
    ...profile,
    id: googleId(profile.id),
    profileId: profile.id,
  })),
];

const emptyForm = () => ({
  inboxIds: [], // and the ones of googleId
  files: [],
  caption: '',
  link: '',
  imageFormat: 'original',
  google: emptyGooglePost(),
  isScheduled: false,
  scheduledAt: '',
});

// What is written in "Nova publicação", or in one that is not out yet.
// options.onlyGoogle: in the page of Google Business, only its profiles.
export function usePostForm(options = {}) {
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
  const goesToGoogle = computed(() => options.onlyGoogle || goesTo(GOOGLE));
  const allowsLink = computed(
    () => goesTo('facebook') && !goesTo('instagram') && !form.value.files.length
  );
  const captionLimit = computed(() => {
    if (goesToGoogle.value) return CAPTION_LIMITS.google;
    return CAPTION_LIMITS[goesTo('instagram') ? 'instagram' : 'facebook'];
  });
  const isBlocked = computed(() =>
    chosen.value.some(({ can_publish: canPublish }) => canPublish === false)
  );

  const contents = computed(() => ({
    inbox_ids: form.value.inboxIds.filter(id => typeof id === 'number'),
    google_profile_ids: chosen.value
      .map(({ profileId }) => profileId)
      .filter(Boolean),
    file_ids: form.value.files.map(({ id }) => id),
    caption: form.value.caption,
    link: allowsLink.value ? form.value.link.trim() : '',
    image_format: form.value.imageFormat,
    google_post: goesToGoogle.value ? form.value.google : {},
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
      inboxIds: targets.map(({ inbox_id: id, google_profile_id: profileId }) =>
        profileId ? googleId(profileId) : id
      ),
      files,
      caption: publication.caption || '',
      link: publication.link || '',
      imageFormat: publication.image_format,
      google: { ...emptyGooglePost(), ...publication.google_post },
      isScheduled: isAhead,
      scheduledAt: isAhead
        ? clockIn(time, timezone.value)
        : nextHourIn(timezone.value),
    };
  };

  // A post is not for Google unless the person says so; in the page of Google
  // it is for the profile that was open there, or for the only one.
  const firstIds = profileId => {
    const ready = connections.value.filter(
      ({ can_publish: canPublish }) => canPublish !== false
    );
    const first = ready.filter(item =>
      options.onlyGoogle
        ? ready.length === 1 || item.profileId === Number(profileId)
        : item.network !== GOOGLE
    );
    return first.map(({ id }) => id);
  };

  // Without an id, a new one.
  const load = async (id, profileId) => {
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
      connections.value = connectionsOf(data, options.onlyGoogle);
      timezone.value = data.meta.timezone;
      isEditable.value = !publication || publication.data.payload.editable;
      if (publication) fill(publication.data.payload);
      else
        form.value = {
          ...emptyForm(),
          inboxIds: firstIds(profileId),
          scheduledAt: nextHourIn(timezone.value),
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
    connections.value = connectionsOf(data, options.onlyGoogle);
  };

  // send: 'draft', 'schedule' or 'now'. Null when it was not kept.
  const save = async send => {
    if (isSaving.value) return null;
    isSaving.value = true;
    saveError.value = '';
    const params = {
      ...contents.value,
      send,
      scheduled_at: send === 'schedule' ? form.value.scheduledAt : undefined,
      ...(publicationId ? {} : { request_id: requestId }),
    };
    try {
      const response = await (publicationId
        ? SocialPublicationsAPI.update(publicationId, params)
        : SocialPublicationsAPI.create(params));
      saved.value = snapshot.value;
      return { isTooLate: isTooLate(params, response) };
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
    goesToGoogle,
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
