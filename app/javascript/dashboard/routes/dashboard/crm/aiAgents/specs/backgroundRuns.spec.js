import { withFullI18n } from 'test-i18n';
import { kindName, rowSummary } from '../backgroundRuns';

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
});
