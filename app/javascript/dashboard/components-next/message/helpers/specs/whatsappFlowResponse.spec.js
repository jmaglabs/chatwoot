import {
  buildFlowResponseEntries,
  formatFlowResponseLabel,
  formatFlowResponseValue,
} from '../whatsappFlowResponse';

describe('whatsappFlowResponse', () => {
  describe('formatFlowResponseLabel', () => {
    it('formats snake case and generated Flow field names', () => {
      expect(formatFlowResponseLabel('flow_token')).toBe('Flow Token');
      expect(formatFlowResponseLabel('screen_0_Rating_0')).toBe(
        'Screen 0 Rating 0'
      );
    });

    it('formats camel case labels', () => {
      expect(formatFlowResponseLabel('appointmentDate')).toBe(
        'Appointment Date'
      );
    });
  });

  describe('formatFlowResponseValue', () => {
    it('formats primitive values', () => {
      expect(formatFlowResponseValue('excellent')).toBe('excellent');
      expect(formatFlowResponseValue(false)).toBe('false');
      expect(formatFlowResponseValue(3)).toBe('3');
    });

    it('formats empty values', () => {
      expect(formatFlowResponseValue(null)).toBe('—');
      expect(formatFlowResponseValue('')).toBe('—');
      expect(formatFlowResponseValue([])).toBe('—');
    });

    it('uses yes and no words for booleans when given', () => {
      expect(formatFlowResponseValue(true, { yes: 'Sim', no: 'Não' })).toBe(
        'Sim'
      );
      expect(formatFlowResponseValue(false, { yes: 'Sim', no: 'Não' })).toBe(
        'Não'
      );
    });

    it('shows option titles instead of ids and joins lists', () => {
      const optionTitles = { '0_basic': 'Básico', '1_pro': 'Pro' };
      expect(formatFlowResponseValue('1_pro', { optionTitles })).toBe('Pro');
      expect(
        formatFlowResponseValue(['0_basic', '1_pro', 'other'], {
          optionTitles,
        })
      ).toBe('Básico, Pro, other');
    });

    it('keeps structured values without losing data', () => {
      expect(formatFlowResponseValue({ day: 'Monday' })).toBe(
        '{\n  "day": "Monday"\n}'
      );
    });
  });

  describe('buildFlowResponseEntries', () => {
    it('builds readable answer entries while keeping the flow token as metadata', () => {
      expect(
        buildFlowResponseEntries({
          flow_token: 'correlation-token',
          rating: 'excellent',
          appointment: { day: 'Monday' },
        })
      ).toEqual([
        { key: 'rating', label: 'Rating', value: 'excellent', copied: false },
        {
          key: 'appointment',
          label: 'Appointment',
          value: '{\n  "day": "Monday"\n}',
          copied: false,
        },
      ]);
    });

    it('uses the Flow labels, option titles and copied marks', () => {
      expect(
        buildFlowResponseEntries(
          { full_name: 'Ana Teste', plan: '1_pro', accepts: true },
          {
            fieldLabels: { full_name: 'Nome completo' },
            fieldOptions: { plan: { '1_pro': 'Pro' } },
            copiedFields: ['full_name'],
            yes: 'Sim',
            no: 'Não',
          }
        )
      ).toEqual([
        {
          key: 'full_name',
          label: 'Nome completo',
          value: 'Ana Teste',
          copied: true,
        },
        { key: 'plan', label: 'Plan', value: 'Pro', copied: false },
        { key: 'accepts', label: 'Accepts', value: 'Sim', copied: false },
      ]);
    });

    it('displays a raw response as a single readable entry', () => {
      expect(buildFlowResponseEntries('{invalid-json')).toEqual([
        {
          key: 'response',
          label: 'Response',
          value: '{invalid-json',
          copied: false,
        },
      ]);
    });
  });
});
