import { onBeforeUnmount, ref } from 'vue';

// A sound with nothing in it, to let the browser play audio later (iOS).
const SILENCE =
  'data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=';
// Some voices stop in the middle of a long text: it is read in pieces.
const PIECE = 200;

export const pieces = text => {
  const sentences = String(text || '').match(/[^.!?;\n]+[.!?;]*\s*/g) || [];
  return sentences
    .flatMap(
      sentence =>
        sentence.match(new RegExp(`.{1,${PIECE}}(\\s|$)|\\S+`, 'g')) || []
    )
    .reduce((list, sentence) => {
      const last = list[list.length - 1];
      if (last !== undefined && last.length + sentence.length <= PIECE)
        list[list.length - 1] = last + sentence;
      else list.push(sentence);
      return list;
    }, [])
    .map(piece => piece.trim())
    .filter(Boolean);
};

const browserVoice = tag => {
  const voices = window.speechSynthesis.getVoices();
  const norm = voice => voice.lang.replace('_', '-').toLowerCase();
  const wanted = tag.toLowerCase();
  const exact = voices.filter(voice => norm(voice) === wanted);
  const near = voices.filter(voice =>
    norm(voice).startsWith(wanted.slice(0, 2))
  );
  const list = exact.length ? exact : near;
  return list.find(voice => voice.localService) || list[0] || null;
};

// Reads an answer of the Conversa por voz aloud: with the voice of the browser
// (no AI cost) or with the audio of a paid voice.
export const useReadAloud = () => {
  const isSpeaking = ref(false);
  let player = null;
  // Changes when the reading stops, so an old one does not touch the screen.
  let reading = 0;

  const synth = () => window.speechSynthesis;
  const audio = () => {
    if (!player) player = new Audio();
    return player;
  };

  const stop = () => {
    reading += 1;
    synth()?.cancel();
    if (player) player.pause();
    isSpeaking.value = false;
  };

  // Called on the tap or key press of the person, before anything is read.
  const prime = paid => {
    stop();
    if (synth()) {
      const empty = new SpeechSynthesisUtterance(' ');
      empty.volume = 0;
      synth().speak(empty);
    }
    if (paid) {
      audio().src = SILENCE;
      audio()
        .play()
        ?.catch(() => {});
    }
  };

  // Resolves false when this browser has no voice.
  const speakWithBrowser = (text, tag) => {
    stop();
    if (!synth()) return false;
    const list = pieces(text);
    if (!list.length) return true;
    const current = reading;
    const voice = browserVoice(tag);
    isSpeaking.value = true;
    list.forEach((piece, index) => {
      const utterance = new SpeechSynthesisUtterance(piece);
      utterance.lang = voice?.lang || tag;
      if (voice) utterance.voice = voice;
      const end = () => {
        if (current === reading && index === list.length - 1)
          isSpeaking.value = false;
      };
      utterance.onend = end;
      utterance.onerror = end;
      synth().speak(utterance);
    });
    return true;
  };

  // Resolves false when the audio cannot be played here.
  const play = async ({ audio: base64, content_type: type }) => {
    stop();
    const current = reading;
    const element = audio();
    element.src = `data:${type};base64,${base64}`;
    element.onended = () => {
      if (current === reading) isSpeaking.value = false;
    };
    isSpeaking.value = true;
    try {
      await element.play();
      return true;
    } catch (error) {
      // Stopped by the person before it started: not a failure.
      if (current !== reading) return true;
      isSpeaking.value = false;
      return false;
    }
  };

  onBeforeUnmount(stop);

  return { isSpeaking, prime, speakWithBrowser, play, stop };
};
