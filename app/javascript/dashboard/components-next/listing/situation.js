// What each situation looks like. The rule that decides it lives on the server
// (app/models/concerns/activity_situation.rb).
export const SITUATION_STYLES = {
  online: {
    badge: 'bg-n-teal-3 text-n-teal-11',
    icon: 'i-lucide-radio',
  },
  active: {
    badge: 'bg-n-blue-3 text-n-blue-11',
    icon: 'i-lucide-circle-check',
  },
  inactive: {
    badge: 'bg-n-slate-3 text-n-slate-11',
    icon: 'i-lucide-moon',
  },
  blocked: {
    badge: 'bg-n-ruby-3 text-n-ruby-11',
    icon: 'i-lucide-ban',
  },
};

export const CONTACT_SITUATIONS = ['active', 'inactive', 'online', 'blocked'];
export const COMPANY_SITUATIONS = ['active', 'inactive'];

// Only a situation that the list has; anything else in the address is ignored.
export const situationFromQuery = (value, situations) =>
  situations.includes(value) ? value : '';
