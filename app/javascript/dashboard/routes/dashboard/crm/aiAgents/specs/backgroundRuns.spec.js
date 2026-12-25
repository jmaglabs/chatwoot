import { withFullI18n } from 'test-i18n';
import { kindName, rowSummary, skipText } from '../backgroundRuns';

const { t } = withFullI18n('pt_BR').global;

describe('background runs texts', () => {
  it('names and sums up the automatic retention (LGPD)', () => {
    const row = {
      grouped: false,
      kind: 'lgpd_retention',
      status: 'ok',
      items_processed: 3,
    };

    expect(kindName(t, 'lgpd_retention')).toBe('Retenção automática (LGPD)');
    expect(rowSummary(t, row)).toBe('Anonimizou 3 contatos parados');
    expect(rowSummary(t, { ...row, items_processed: 1 })).toBe(
      'Anonimizou 1 contato parado'
    );
    expect(rowSummary(t, { ...row, items_processed: 0 })).toBe(
      'Não anonimizou contatos'
    );
  });

  it('names and sums up the AI analysis of what is pending', () => {
    const row = {
      grouped: false,
      kind: 'pending_analysis',
      status: 'ok',
      items_processed: 12,
    };

    expect(kindName(t, 'pending_analysis')).toBe(
      'Análise de pendências das conversas'
    );
    expect(rowSummary(t, row)).toBe('Analisou 12 conversas');
    expect(
      rowSummary(t, { grouped: true, kind: 'pending_analysis', calls: 1 })
    ).toBe('Analisou 1 conversa');
    expect(skipText(t, 'rate_limited')).toBe(
      'O provedor da IA pediu muitas vezes para ir mais devagar. Rode de novo mais tarde.'
    );
    expect(skipText(t, 'disabled')).toBe('A IA está desligada nesta conta.');
  });
});
