import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  getAllowedFileTypesByChannel,
  getMaxUploadSizeByChannel,
} from '@chatwoot/utils';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  DEFAULT_MAXIMUM_FILE_UPLOAD_SIZE,
  checkFileSizeLimit,
  resolveMaximumFileUploadSize,
} from 'shared/helpers/FileHelper';

let uploadSequence = 0;

// Files attached in the mailbox composers. They are sent together with the
// email (multipart), with the same size limits as the email reply box.
// Items follow the AttachmentPreviews shape: { resource: { id, name, type },
// thumb } plus `forwardedAttachmentId` for files kept from a forwarded email.
export const useComposerAttachments = () => {
  const { t } = useI18n();
  const globalConfig = useMapGetter('globalConfig/get');
  const attachments = ref([]);
  const objectUrls = new Set();

  const acceptedTypes = getAllowedFileTypesByChannel({
    channelType: INBOX_TYPES.EMAIL,
  });

  const maxSizeFor = mime => {
    const installationLimit = resolveMaximumFileUploadSize(
      globalConfig.value?.maximumFileUploadSize
    );
    const channelLimit = getMaxUploadSizeByChannel({
      channelType: INBOX_TYPES.EMAIL,
      mime,
    });
    if (channelLimit === DEFAULT_MAXIMUM_FILE_UPLOAD_SIZE) {
      return installationLimit;
    }
    return Math.min(channelLimit, installationLimit);
  };

  const previewUrl = file => {
    const canPreview =
      String(file.type || '').startsWith('image/') &&
      typeof URL !== 'undefined' &&
      typeof URL.createObjectURL === 'function';
    if (!canPreview) return '';
    const url = URL.createObjectURL(file);
    objectUrls.add(url);
    return url;
  };

  const addFiles = (fileList = []) => {
    const added = [];
    Array.from(fileList).forEach(file => {
      const maxSize = maxSizeFor(file.type);
      if (!checkFileSizeLimit(file, maxSize)) {
        useAlert(
          t('CONVERSATION.FILE_SIZE_LIMIT', {
            MAXIMUM_SUPPORTED_FILE_UPLOAD_SIZE: maxSize,
          })
        );
        return;
      }
      uploadSequence += 1;
      added.push({
        thumb: previewUrl(file),
        resource: {
          id: `upload-${uploadSequence}`,
          name: file.name,
          type: file.type || '',
          file,
        },
      });
    });
    if (added.length) attachments.value = [...attachments.value, ...added];
  };

  const setAttachments = list => {
    attachments.value = Array.isArray(list) ? list : [];
  };

  const clear = () => {
    attachments.value = [];
  };

  const uploadedFiles = computed(() =>
    attachments.value
      .filter(item => item.resource?.file)
      .map(item => item.resource.file)
  );

  const forwardedAttachmentIds = computed(() =>
    attachments.value
      .filter(item => item.forwardedAttachmentId)
      .map(item => item.forwardedAttachmentId)
  );

  onBeforeUnmount(() => {
    objectUrls.forEach(url => URL.revokeObjectURL(url));
    objectUrls.clear();
  });

  return {
    attachments,
    acceptedTypes,
    addFiles,
    setAttachments,
    clear,
    uploadedFiles,
    forwardedAttachmentIds,
  };
};
