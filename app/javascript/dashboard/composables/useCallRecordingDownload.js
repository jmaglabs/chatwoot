import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import format from 'date-fns/format';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAlert } from 'dashboard/composables';
import { downloadBlob } from 'dashboard/helper/downloadHelper';

const SOURCES = {
  whatsapp: { api: WhatsappVoiceCallsAPI, extension: 'ogg' },
  twilio: { api: TwilioVoiceCallsAPI, extension: 'mp3' },
};

/**
 * "Baixar gravação": only for administrators, and the server refuses anyone else.
 * The name of the file has the number and the day of the call, never who the customer is.
 */
export function useCallRecordingDownload() {
  const { t } = useI18n();
  const { isAdmin } = useAdmin();
  const isDownloading = ref(false);

  // ligacao-12-2026-12-28.ogg; a transferred call has one file per part: ligacao-12-2026-12-28-parte-1.mp3
  const fileName = ({ number, callId, createdAt, source, parts }, index) =>
    [
      t('WHATSAPP_VOICE_CALL.CAPTURES.FILE_NAME'),
      number || callId,
      createdAt && format(new Date(createdAt * 1000), 'yyyy-MM-dd'),
      parts > 1 &&
        `${t('WHATSAPP_VOICE_CALL.CAPTURES.FILE_PART')}-${index + 1}`,
    ]
      .filter(Boolean)
      .join('-')
      .concat('.', SOURCES[source].extension);

  // `createdAt` in seconds, as the API sends it. All the parts, or none when one of them fails.
  const downloadRecording = async call => {
    if (isDownloading.value) return;
    isDownloading.value = true;
    try {
      const files = await Promise.all(
        Array.from({ length: call.parts || 1 }, (_, part) =>
          SOURCES[call.source].api.downloadRecording(call.callId, part)
        )
      );
      files.forEach(({ data }, index) =>
        downloadBlob(fileName(call, index), data)
      );
    } catch {
      useAlert(t('WHATSAPP_VOICE_CALL.CAPTURES.DOWNLOAD_ERROR'));
    } finally {
      isDownloading.value = false;
    }
  };

  return { canDownload: isAdmin, isDownloading, downloadRecording };
}
