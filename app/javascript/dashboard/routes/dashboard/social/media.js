// What the "Biblioteca" takes; the same types as Social::Upload.
const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
const VIDEO_TYPES = ['video/mp4', 'video/quicktime'];
const MEASURE_TIMEOUT = 8000;

export const PHOTO_TYPES = IMAGE_TYPES.join(',');
export const ACCEPTED_TYPES = [...IMAGE_TYPES, ...VIDEO_TYPES].join(',');

export const kindOf = ({ type }) => {
  if (IMAGE_TYPES.includes(type)) return 'image';
  return VIDEO_TYPES.includes(type) ? 'video' : null;
};

// 75_000 => "1:15"
export const formatDuration = milliseconds => {
  const seconds = Math.round(milliseconds / 1000);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
};

// The size and the duration of a video, which only the browser can read here.
// Without an answer, such as from a codec that it does not know: {}.
export const measureVideo = file =>
  new Promise(resolve => {
    const video = document.createElement('video');
    const url = URL.createObjectURL(file);
    let timer = null;
    const finish = measures => {
      clearTimeout(timer);
      video.removeAttribute('src');
      URL.revokeObjectURL(url);
      resolve(measures);
    };
    timer = setTimeout(() => finish({}), MEASURE_TIMEOUT);
    video.preload = 'metadata';
    video.onerror = () => finish({});
    video.onloadedmetadata = () => {
      const { videoWidth: width, videoHeight: height, duration } = video;
      const measures = { width, height, duration_ms: duration * 1000 };
      finish(
        Object.fromEntries(
          Object.entries(measures)
            .filter(([, value]) => Number.isFinite(value) && value > 0)
            .map(([key, value]) => [key, Math.round(value)])
        )
      );
    };
    video.src = url;
  });
