// What both sides hear at the start of a call that is recorded or transcribed,
// word for word from Meta's documentation. Meta then reads the purpose written
// by the administrator. English variants use the same text.
const ANNOUNCEMENTS = {
  en: {
    record: 'This call will be recorded for:',
    transcribe: 'This call will be transcribed for:',
    both: 'This call will be recorded and transcribed for:',
  },
  nl: {
    record: 'Deze oproep wordt opgenomen voor:',
    transcribe: 'Deze oproep wordt getranscribeerd voor:',
    both: 'Deze oproep wordt opgenomen en getranscribeerd voor:',
  },
  fr: {
    record: 'Cet appel sera enregistré pour :',
    transcribe: 'Cet appel sera transcrit pour :',
    both: 'Cet appel sera enregistré et transcrit pour :',
  },
  de: {
    record: 'Dieser Anruf wird aufgezeichnet für:',
    transcribe: 'Dieser Anruf wird transkribiert für:',
    both: 'Dieser Anruf wird aufgezeichnet und transkribiert für:',
  },
  hi: {
    record: 'यह कॉल इन उद्देश्यों के लिए रिकॉर्ड की जाएगी:',
    transcribe: 'इस कॉल को इन उद्देश्यों के लिए ट्रांसक्राइब किया जाएगा:',
    both: 'यह कॉल इन उद्देश्यों के लिए रिकॉर्ड और ट्रांसक्राइब की जाएगी:',
  },
  it: {
    record: 'Questa chiamata verrà registrata per:',
    transcribe: 'Questa chiamata verrà trascritta per:',
    both: 'Questa chiamata verrà registrata e trascritta per:',
  },
  kn: {
    record: 'ಈ ಕರೆಯನ್ನು ಇದಕ್ಕಾಗಿ ರೆಕಾರ್ಡ್ ಮಾಡಲಾಗುತ್ತದೆ:',
    transcribe: 'ಈ ಕರೆಯನ್ನು ಇದಕ್ಕಾಗಿ ಟ್ರಾನ್ಸ್‌ಕ್ರೈಬ್ ಮಾಡಲಾಗುತ್ತದೆ:',
    both: 'ಈ ಕರೆಯನ್ನು ರೆಕಾರ್ಡ್ ಮಾಡಲಾಗುತ್ತದೆ ಮತ್ತು ಟ್ರಾನ್ಸ್‌ಕ್ರೈಬ್ ಮಾಡಲಾಗುತ್ತದೆ:',
  },
  pt: {
    record: 'Esta ligação será gravada para:',
    transcribe: 'Esta ligação será transcrita para:',
    both: 'Esta ligação será gravada e transcrita para:',
  },
  es: {
    record: 'Esta llamada se grabará para:',
    transcribe: 'Esta llamada se transcribirá para:',
    both: 'Esta llamada se grabará y transcribirá con el siguiente fin:',
  },
  es_ES: {
    record: 'Esta llamada se grabará con este fin:',
    transcribe: 'Esta llamada se transcribirá con este fin:',
    both: 'Esta llamada se grabará y transcribirá con este fin:',
  },
  te: {
    record: 'ఈ కాల్‌ను దీని కోసం రికార్డ్ చేయడం జరుగుతుంది:',
    transcribe: 'ఈ కాల్‌ను దీని కోసం ట్రాన్స్‌క్రైబ్ చేయడం జరుగుతుంది:',
    both: 'ఈ కాల్‌ను దీని కోసం రికార్డ్ చేసి, ట్రాన్స్‌క్రైబ్ చేయడం జరుగుతుంది:',
  },
  vi: {
    record: 'Cuộc gọi này sẽ được ghi âm để:',
    transcribe: 'Cuộc gọi này sẽ được chép lời để:',
    both: 'Cuộc gọi này sẽ được ghi âm và chép lời để:',
  },
};

// Meta's codes whose name in Intl is not the one people know them by: `pt` is
// the Portuguese of Brazil and `es` is the Spanish of Latin America.
const LANGUAGE_TAGS = { pt: 'pt-BR', es: 'es-419' };

export const callAnnouncement = ({ record, transcribe, purpose, language }) => {
  if (!record && !transcribe) return '';
  const texts =
    ANNOUNCEMENTS[language] || ANNOUNCEMENTS[language?.split('_')[0]];
  if (!texts) return '';
  const kind = record ? 'record' : 'transcribe';
  return `${texts[record && transcribe ? 'both' : kind]} ${purpose || '…'}`;
};

// Name of an announcement language in the language of the screen.
export const announcementLanguageName = (code, locale) => {
  const tag = LANGUAGE_TAGS[code] || code.replace(/_/g, '-');
  try {
    // Chatwoot locales use underscores (pt_BR); Intl needs pt-BR.
    const names = new Intl.DisplayNames([locale.replace(/_/g, '-')], {
      type: 'language',
    });
    const name = names.of(tag);
    return name.charAt(0).toLocaleUpperCase() + name.slice(1);
  } catch {
    return tag;
  }
};
