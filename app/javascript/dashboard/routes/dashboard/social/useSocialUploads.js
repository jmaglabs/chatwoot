import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import { formatBytes } from 'shared/helpers/FileHelper';
import { errorText } from '../instagramComments/errors';
import { kindOf, measureVideo } from './media';

// Sends files one after the other. Those that failed stay on the list with the
// reason. limits: { image, video } in bytes; onDone gets the ones that were kept,
// after the last one.
export function useSocialUploads({ limits, onDone }) {
  const { t } = useI18n();
  const uploads = ref([]); // { id, name, percent, error }
  let lastId = 0;
  let isRunning = false;
  const queue = [];

  const change = (id, values) => {
    uploads.value = uploads.value.map(upload =>
      upload.id === id ? { ...upload, ...values } : upload
    );
  };
  const dismiss = id => {
    uploads.value = uploads.value.filter(upload => upload.id !== id);
  };

  const refusalOf = file => {
    const kind = kindOf(file);
    if (!kind) return t('SOCIAL_MEDIA.LIBRARY.UPLOADS.TYPE_ERROR');
    const limit = limits.value?.[kind];
    if (!limit || file.size <= limit) return '';
    return t('SOCIAL_MEDIA.LIBRARY.UPLOADS.SIZE_ERROR', {
      limit: formatBytes(limit, 0),
    });
  };

  const send = async ({ id, file, collectionIds }) => {
    change(id, { percent: 0 });
    try {
      const { data } = await SocialFilesAPI.upload({
        file,
        collectionIds,
        measures: kindOf(file) === 'video' ? await measureVideo(file) : {},
        onUploadProgress: ({ loaded, total }) =>
          total && change(id, { percent: Math.floor((loaded / total) * 100) }),
      });
      dismiss(id);
      return [data.payload];
    } catch (error) {
      change(id, {
        error: errorText(error, t('SOCIAL_MEDIA.LIBRARY.UPLOADS.ERROR')),
      });
      return [];
    }
  };

  const run = async (sent = []) => {
    const next = queue.shift();
    if (!next) return sent;
    return run([...sent, ...(await send(next))]);
  };

  const add = async (files, collectionIds = []) => {
    const added = files.map(file => {
      lastId += 1;
      return { id: lastId, file, collectionIds, error: refusalOf(file) };
    });
    uploads.value = [
      ...uploads.value,
      ...added.map(({ id, file, error }) => ({ id, name: file.name, error })),
    ];
    queue.push(...added.filter(({ error }) => !error));
    if (isRunning || !queue.length) return;

    isRunning = true;
    const sent = await run();
    isRunning = false;
    const count = sent.length;
    if (!count) return;
    useAlert(t('SOCIAL_MEDIA.LIBRARY.UPLOADS.DONE', { count }, count));
    onDone(sent);
  };

  return {
    uploads,
    isUploading: computed(() => uploads.value.some(({ error }) => !error)),
    add,
    dismiss,
  };
}
