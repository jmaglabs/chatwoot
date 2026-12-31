import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import { apiErrorMessage } from '../helpers';

const READING_POLL_MS = 3000;
const DEFAULT_META = {
  kinds: ['pdf', 'docx', 'txt', 'md', 'csv', 'xlsx'],
  max_file_size: 10 * 1024 * 1024,
};

// Files of the knowledge base: sends them one by one, says why one was refused
// and follows the ones the server is still reading.
export const useKnowledgeFiles = () => {
  const { t } = useI18n();

  const files = ref([]);
  const meta = ref({ ...DEFAULT_META });
  // Chosen files on their way, the first one is being sent now.
  const queue = ref([]);
  const refused = ref([]);

  let timer = null;
  let nextKey = 0;
  let isSending = false;
  let isGone = false;

  const maxMegabytes = computed(() =>
    Math.round(meta.value.max_file_size / (1024 * 1024))
  );
  const accept = computed(() =>
    meta.value.kinds.map(kind => `.${kind}`).join(',')
  );

  const readingIds = () =>
    files.value.filter(file => file.status === 'reading').map(file => file.id);

  // Only the files that were being read change here, so a late answer never
  // undoes a switch or brings a deleted file back.
  const refreshReading = async () => {
    const waiting = new Set(readingIds());
    const { data } = await CrmKnowledgeFilesAPI.get();
    const fresh = new Map(data.payload.map(file => [file.id, file]));
    files.value = files.value.flatMap(file => {
      if (!waiting.has(file.id)) return [file];
      return fresh.has(file.id) ? [fresh.get(file.id)] : [];
    });
  };

  const followReading = () => {
    clearTimeout(timer);
    if (isGone || !readingIds().length) return;
    timer = setTimeout(async () => {
      try {
        await refreshReading();
      } catch (error) {
        // The next round tries again.
      }
      followReading();
    }, READING_POLL_MS);
  };

  const load = async () => {
    const { data } = await CrmKnowledgeFilesAPI.get();
    files.value = data.payload || [];
    meta.value = { ...DEFAULT_META, ...(data.meta || {}) };
    followReading();
  };

  const refusal = file => {
    const kind = file.name.split('.').pop().toLowerCase();
    if (!file.name.includes('.') || !meta.value.kinds.includes(kind)) {
      return t('CRM_KNOWLEDGE.FILES.WRONG_TYPE', { max: maxMegabytes.value });
    }
    if (file.size > meta.value.max_file_size) {
      return t('CRM_KNOWLEDGE.FILES.TOO_BIG', { max: maxMegabytes.value });
    }
    return '';
  };

  const refuse = (file, reason) => {
    nextKey += 1;
    refused.value.push({ key: nextKey, name: file.name, reason });
  };

  const send = async () => {
    if (isSending) return;
    isSending = true;
    while (queue.value.length) {
      const { file, subject } = queue.value[0];
      try {
        // eslint-disable-next-line no-await-in-loop
        const { data } = await CrmKnowledgeFilesAPI.upload(file, subject);
        files.value.unshift(data.payload);
        followReading();
      } catch (error) {
        refuse(
          file,
          apiErrorMessage(error, t('CRM_KNOWLEDGE.FILES.SEND_ERROR'))
        );
      }
      queue.value.shift();
    }
    isSending = false;
  };

  const add = async (chosen, subject = null) => {
    const list = Array.from(chosen || []);
    if (!list.length) return;
    refused.value = [];
    list.forEach(file => {
      const reason = refusal(file);
      if (reason) {
        refuse(file, reason);
        return;
      }
      nextKey += 1;
      queue.value.push({
        key: nextKey,
        name: file.name,
        size: file.size,
        file,
        subject,
      });
    });
    await send();
  };

  // `change` is { active } or { subject }.
  const update = async (file, change) => {
    const { data } = await CrmKnowledgeFilesAPI.update(file.id, change);
    files.value = files.value.map(row =>
      row.id === file.id ? data.payload : row
    );
  };

  const remove = async file => {
    await CrmKnowledgeFilesAPI.delete(file.id);
    files.value = files.value.filter(row => row.id !== file.id);
  };

  onBeforeUnmount(() => {
    isGone = true;
    clearTimeout(timer);
  });

  return {
    files,
    queue,
    refused,
    accept,
    maxMegabytes,
    load,
    add,
    update,
    remove,
  };
};
