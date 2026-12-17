import en from 'dashboard/i18n/locale/en/crmCampaigns.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/crmCampaigns.json';
import {
  COUNTERS,
  KINDS,
  campaignForm,
  campaignPayload,
  campaignStatusClass,
  counterTextClass,
  recipientStatusClass,
} from './constants';

const keysOf = (object, prefix = '') =>
  Object.entries(object).flatMap(([key, value]) =>
    value && typeof value === 'object'
      ? keysOf(value, `${prefix}${key}.`)
      : [`${prefix}${key}`]
  );

describe('campaign constants', () => {
  it('builds an empty form with nothing preselected', () => {
    expect(campaignForm()).toEqual({
      name: '',
      kind: '',
      content: '',
      flowId: '',
      funnelId: '',
      stageIds: [],
      inboxIds: [],
      label: '',
    });
  });

  it('round-trips a campaign of the API into the payload', () => {
    const form = campaignForm({
      name: 'Convite',
      kind: 'message',
      content: 'Oi',
      audience: { funnel_id: 1, stage_ids: [2], inbox_ids: [3], label: 'vip' },
    });

    expect(campaignPayload(form)).toEqual({
      name: 'Convite',
      kind: 'message',
      content: 'Oi',
      audience: { funnel_id: 1, stage_ids: [2], inbox_ids: [3], label: 'vip' },
    });
  });

  it('only sends the field of the chosen kind', () => {
    const form = { ...campaignForm(), kind: 'flow', content: 'x', flowId: '7' };

    expect(campaignPayload(form)).not.toHaveProperty('content');
    expect(campaignPayload(form).followup_flow_id).toBe(7);
  });

  it('uses red only for failures and amber for what is waiting', () => {
    expect(recipientStatusClass('failed')).toContain('text-n-ruby-11');
    expect(recipientStatusClass('pending')).toContain('text-n-amber-11');
    expect(recipientStatusClass('queued')).toContain('text-n-amber-11');
    expect(recipientStatusClass('skipped')).not.toMatch(/ruby|amber/);
    expect(campaignStatusClass('running')).toContain('text-n-amber-11');
    expect(campaignStatusClass('cancelled')).not.toMatch(/ruby|amber/);
    expect(counterTextClass('failed', 0)).toBe('text-n-slate-12');
    expect(counterTextClass('failed', 2)).toBe('text-n-ruby-11');
  });

  it('has the same translation keys in English and Portuguese', () => {
    expect(keysOf(ptBR).sort()).toEqual(keysOf(en).sort());
  });

  it('translates every kind, status and counter', () => {
    const copy = en.CRM_CAMPAIGNS;
    KINDS.forEach(kind => {
      expect(copy.KINDS[kind]).toBeTruthy();
      expect(copy.KIND_HINTS[kind]).toBeTruthy();
    });
    ['draft', 'running', 'finished', 'cancelled'].forEach(status => {
      expect(copy.STATUSES[status]).toBeTruthy();
    });
    Object.values(COUNTERS)
      .flat()
      .forEach(status => {
        expect(copy.RECIPIENT_STATUSES[status]).toBeTruthy();
      });
  });
});
