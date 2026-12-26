import { withFullI18n } from 'test-i18n';
import {
  kindName,
  rowSummary,
  skipText,
  withoutScoreText,
} from '../backgroundRuns';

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

  it('says why conversations have no score, apart from the failures', () => {
    const text = numbers => withoutScoreText(t, { without_score: numbers });

    expect(withoutScoreText(t, {})).toBe('');
    expect(text({ errors: 0 })).toBe('');
    expect(text({ no_customer: 54 })).toBe('Sem nota: 54 sem fala do cliente');
    expect(text({ errors: 97 })).toBe('Sem nota: 97 com falha');
    expect(
      text({
        no_customer: 54,
        not_applicable: 3,
        errors: 14,
        error_reasons: { no_answer: 2, truncated: 11, brand_new: 1 },
      })
    ).toBe(
      'Sem nota: 54 sem fala do cliente · 3 em que os critérios não se aplicam · 14 com falha (resposta cortada: 11, sem resposta da IA: 2, outro motivo: 1)'
    );
    [
      ['not_json', 'resposta fora do formato: 1'],
      ['no_scores', 'resposta sem notas: 1'],
      ['other_scores', 'notas de outros critérios: 1'],
      ['not_saved', 'nota não gravada: 1'],
    ].forEach(([reason, expected]) =>
      expect(text({ errors: 1, error_reasons: { [reason]: 1 } })).toContain(
        expected
      )
    );
  });
});
