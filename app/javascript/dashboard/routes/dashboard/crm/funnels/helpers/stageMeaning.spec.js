import {
  aiDescriptionPayload,
  meaningFormValue,
  meaningPayload,
  routesFormValues,
  routesPayload,
} from './stageMeaning';
import { NO_VALUE, ROUTABLE_EVENTS } from './constants';

describe('stage meaning helpers', () => {
  it('shows no preselected meaning when none is saved', () => {
    expect(meaningFormValue(null)).toBe('');
    expect(meaningFormValue('something_else')).toBe('');
    expect(meaningFormValue('proposal')).toBe('proposal');
  });

  it('sends null for "none", no choice or unknown values', () => {
    expect(meaningPayload('')).toBeNull();
    expect(meaningPayload(NO_VALUE)).toBeNull();
    expect(meaningPayload('won')).toBeNull();
    expect(meaningPayload('no_show')).toBe('no_show');
  });

  it('trims the description for the AI', () => {
    expect(aiDescriptionPayload('  Cliente pediu proposta ')).toBe(
      'Cliente pediu proposta'
    );
    expect(aiDescriptionPayload('   ')).toBeNull();
    expect(aiDescriptionPayload(null)).toBeNull();
  });
});

describe('event route helpers', () => {
  const stages = [{ id: 31 }, { id: 32 }];

  it('fills one value per event, empty when there is no valid route', () => {
    const values = routesFormValues(
      { customer_replied: 32, case_opened: 99 },
      stages
    );

    expect(Object.keys(values)).toEqual(ROUTABLE_EVENTS);
    expect(values.customer_replied).toBe(32);
    expect(values.case_opened).toBe('');
    expect(values.lead_received).toBe('');
    expect(routesFormValues(null, stages).customer_replied).toBe('');
  });

  it('sends only the events with a stage', () => {
    expect(
      routesPayload({
        customer_replied: 32,
        case_opened: '31',
        conversation_resolved: NO_VALUE,
        lead_received: '',
        unknown_event: 31,
      })
    ).toEqual({ customer_replied: 32, case_opened: 31 });
    expect(routesPayload({})).toEqual({});
  });
});
