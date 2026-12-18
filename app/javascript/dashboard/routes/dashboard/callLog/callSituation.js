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

export const CALL_SITUATION_STYLES = {
  live: { badge: 'bg-n-blue-3 text-n-blue-11', icon: 'i-lucide-radio' },
  answered: { badge: 'bg-n-teal-3 text-n-teal-11', icon: 'i-lucide-check' },
  missed: {
    badge: 'bg-n-amber-3 text-n-amber-11',
    icon: 'i-lucide-phone-missed',
  },
  no_answer: {
    badge: 'bg-n-slate-3 text-n-slate-11',
    icon: 'i-lucide-phone-off',
  },
  rejected: { badge: 'bg-n-slate-3 text-n-slate-11', icon: 'i-lucide-ban' },
  failed: {
    badge: 'bg-n-ruby-3 text-n-ruby-11',
    icon: 'i-lucide-triangle-alert',
  },
};
