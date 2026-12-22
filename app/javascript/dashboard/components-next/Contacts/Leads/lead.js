// Situation and temperature of a lead: the values the server accepts
// (app/models/concerns/crm_lead_pipeline.rb) and how each one looks. Red and
// amber stay out: on screen they mean an error and something pending.
export const LEAD_STATUSES = [
  'new',
  'contacted',
  'qualified',
  'customer',
  'lost',
];
export const LEAD_TEMPERATURES = ['hot', 'warm', 'cold'];
export const LOST_REASONS = [
  'price',
  'no_answer',
  'competitor',
  'not_interested',
  'bad_fit',
  'other',
];

export const LEAD_STYLES = {
  status: {
    new: { icon: 'i-lucide-sparkles', badge: 'bg-n-slate-3 text-n-slate-12' },
    contacted: {
      icon: 'i-lucide-message-circle',
      badge: 'bg-n-blue-3 text-n-blue-11',
    },
    qualified: {
      icon: 'i-lucide-star',
      badge: 'bg-n-iris-3 text-n-iris-11',
    },
    customer: {
      icon: 'i-lucide-badge-check',
      badge: 'bg-n-teal-3 text-n-teal-11',
    },
    lost: { icon: 'i-lucide-circle-x', badge: 'bg-n-slate-3 text-n-slate-11' },
  },
  temperature: {
    hot: { icon: 'i-lucide-flame', badge: 'bg-n-iris-9 text-white' },
    warm: { icon: 'i-lucide-thermometer', badge: 'bg-n-iris-3 text-n-iris-11' },
    cold: { icon: 'i-lucide-snowflake', badge: 'bg-n-blue-3 text-n-blue-11' },
    none: {
      icon: 'i-lucide-circle-dashed',
      badge:
        'text-n-slate-11 outline outline-1 -outline-offset-1 outline-n-weak',
    },
  },
};

// Tabs of the leads list and the filters each one sends. Without a tab in the
// address the page shows the open leads.
export const LEAD_TAB_FILTERS = {
  open: { lead_status: 'open' },
  hot: { lead_status: 'open', lead_temperature: 'hot' },
  warm: { lead_status: 'open', lead_temperature: 'warm' },
  cold: { lead_status: 'open', lead_temperature: 'cold' },
  customer: { lead_status: 'customer' },
  lost: { lead_status: 'lost' },
};
export const LEAD_TABS = Object.keys(LEAD_TAB_FILTERS);
export const leadTabFilters = tab => LEAD_TAB_FILTERS[tab || 'open'];

// Sent on the emitter when a lead changes on screen ({ contactId, source }),
// so the Lead switch and the lead record show the same thing.
export const LEAD_CHANGED_EVENT = 'crm-lead-changed';

// Filters of the leads list besides the tab (app/finders/contact_list_finder.rb).
// In the address they are "origin" and "next_step".
export const LEAD_ORIGINS = ['rule', 'manual', 'lead_source', 'prospector'];
export const LEAD_NEXT_STEPS = ['overdue', 'scheduled', 'none'];
export const LEAD_ADDRESS_FILTERS = {
  origin: LEAD_ORIGINS,
  next_step: LEAD_NEXT_STEPS,
};

// What a saved view keeps (app/models/crm_lead_view.rb). The open tab is the
// one without a tab, so it is not kept.
export const leadViewFilters = ({ situation, origin, next_step: nextStep }) =>
  Object.fromEntries(
    Object.entries({
      tab: situation === 'open' ? '' : situation,
      lead_origin: origin,
      lead_next_step: nextStep,
    }).filter(([, value]) => value)
  );
export const leadViewOf = (filters = {}) => ({
  situation: filters.tab || '',
  origin: filters.lead_origin || '',
  next_step: filters.lead_next_step || '',
});
export const isSameLeadView = (one, other) => {
  const keys = new Set([...Object.keys(one), ...Object.keys(other)]);
  return [...keys].every(key => (one[key] || '') === (other[key] || ''));
};
