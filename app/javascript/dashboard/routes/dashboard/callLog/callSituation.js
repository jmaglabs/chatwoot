// What each situation of a call looks like. Red is only for what broke. The rule
// that decides the situation lives on the server (app/finders/call_log_finder.rb).
export const CALL_SITUATIONS = [
  'answered',
  'missed',
  'no_answer',
  'rejected',
  'failed',
  'live',
];

// Filter choices: 'unreturned' is a missed call nobody answered later. It is
// not a situation of the call, so it has no badge.
export const CALL_SITUATION_FILTERS = CALL_SITUATIONS.flatMap(situation =>
  situation === 'missed' ? [situation, 'unreturned'] : [situation]
);

// `badge` is the pill of the table; `text` is the same color without the pill, for the
// cards of the phone.
export const CALL_SITUATION_STYLES = {
  live: {
    badge: 'bg-n-blue-3 text-n-blue-11',
    text: 'text-n-blue-11',
    icon: 'i-lucide-radio',
  },
  answered: {
    badge: 'bg-n-teal-3 text-n-teal-11',
    text: 'text-n-teal-11',
    icon: 'i-lucide-check',
  },
  missed: {
    badge: 'bg-n-amber-3 text-n-amber-11',
    text: 'text-n-amber-11',
    icon: 'i-lucide-phone-missed',
  },
  no_answer: {
    badge: 'bg-n-slate-3 text-n-slate-11',
    text: 'text-n-slate-11',
    icon: 'i-lucide-phone-off',
  },
  rejected: {
    badge: 'bg-n-slate-3 text-n-slate-11',
    text: 'text-n-slate-11',
    icon: 'i-lucide-ban',
  },
  failed: {
    badge: 'bg-n-ruby-3 text-n-ruby-11',
    text: 'text-n-ruby-11',
    icon: 'i-lucide-triangle-alert',
  },
};
