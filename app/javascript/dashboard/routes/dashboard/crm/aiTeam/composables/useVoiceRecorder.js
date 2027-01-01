import { onBeforeUnmount, ref } from 'vue';
import { remuxWebmToOgg } from 'dashboard/components/widgets/WootWriter/utils/webmOpusToOgg';

// Shorter than this is an accidental tap: nothing is sent.
const MIN_MS = 500;
// Enough for speech, and small to send.
const BITS_PER_SECOND = 32000;

// Every AI of the account takes OGG; not every one takes the WebM of the browser.
const toSend = async blob => {
  if (!blob.type.startsWith('audio/webm')) return blob;
  try {
    return await remuxWebmToOgg(blob);
  } catch (error) {
    return blob;
  }
};

// One turn of the Conversa por voz: records until stop() or the time limit and
// gives the audio to onAudio (null when too short). cancel() throws it away, so
// nothing is sent and nothing is charged.
export const useVoiceRecorder = ({ maxSeconds, onAudio }) => {
  const isRecording = ref(false);
  let recorder = null;
  let stream = null;
  let timer = null;
  // Changes on every start, stop and cancel: a microphone that the browser only
  // gives later (the permission question) is then closed.
  let attempt = 0;
  let isStarting = false;

  const release = () => {
    clearTimeout(timer);
    stream?.getTracks().forEach(track => track.stop());
    stream = null;
    recorder = null;
    isRecording.value = false;
  };

  const stop = () => {
    attempt += 1;
    isStarting = false;
    if (recorder?.state === 'recording') recorder.stop();
  };

  const cancel = () => {
    attempt += 1;
    isStarting = false;
    if (recorder) {
      recorder.ondataavailable = null;
      recorder.onstop = null;
      if (recorder.state !== 'inactive') recorder.stop();
    }
    release();
  };

  // Resolves false when the browser gives no microphone.
  const start = async () => {
    if (isStarting || recorder) return true;
    attempt += 1;
    const current = attempt;
    isStarting = true;
    let media = null;
    try {
      media = await navigator.mediaDevices.getUserMedia({ audio: true });
      if (current !== attempt) {
        media.getTracks().forEach(track => track.stop());
        return true;
      }
      stream = media;
      recorder = new MediaRecorder(media, {
        audioBitsPerSecond: BITS_PER_SECOND,
      });
      const chunks = [];
      const startedAt = Date.now();
      recorder.ondataavailable = event => {
        if (event.data?.size) chunks.push(event.data);
      };
      recorder.onstop = async () => {
        const type = recorder?.mimeType || chunks[0]?.type || '';
        const short = Date.now() - startedAt < MIN_MS || !chunks.length;
        release();
        onAudio(short ? null : await toSend(new Blob(chunks, { type })));
      };
      recorder.start();
      isRecording.value = true;
      timer = setTimeout(stop, maxSeconds() * 1000);
      return true;
    } catch (error) {
      media?.getTracks().forEach(track => track.stop());
      release();
      return current !== attempt;
    } finally {
      if (current === attempt) isStarting = false;
    }
  };

  onBeforeUnmount(cancel);

  return { isRecording, start, stop, cancel };
};
