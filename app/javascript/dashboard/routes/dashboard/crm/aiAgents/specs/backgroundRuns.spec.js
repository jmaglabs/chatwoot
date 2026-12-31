import { withFullI18n } from 'test-i18n';
import {
  errorText,
  isPartial,
  kindName,
  noteText,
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

  it('names and sums up the memory of the contacts', () => {
    const row = { grouped: true, kind: 'contact_memory', calls: 1 };

    expect(kindName(t, 'contact_memory')).toBe('Memória dos contatos');
    expect(rowSummary(t, row)).toBe(
      'Atualizou a memória dos contatos em 1 leitura'
    );
    expect(rowSummary(t, { ...row, calls: 40 })).toBe(
      'Atualizou a memória dos contatos em 40 leituras'
    );
  });

  it('names and sums up the answers to Google reviews', () => {
    const row = {
      grouped: false,
      kind: 'google_review_replies',
      status: 'ok',
      items_processed: 9,
      items_created: 7,
      failed: 2,
      stopped: 'no_answer',
    };

    expect(kindName(t, row.kind)).toBe('Respostas a avaliações do Google');
    expect(rowSummary(t, row)).toBe(
      'Preparou 7 respostas a avaliações do Google'
    );
    expect(noteText(t, row)).toBe(
      'Parou antes do fim: a IA não respondeu várias vezes seguidas. 2 avaliações ficaram sem resposta preparada.'
    );
    expect(
      rowSummary(t, { grouped: true, kind: 'google_review_reply', calls: 1 })
    ).toBe('Leu 1 avaliação nova do Google');
  });

  it('says why a run of Google reviews wrote nothing', () => {
    const note = row =>
      noteText(t, { kind: 'google_review_replies', status: 'skipped', ...row });

    expect(note({ stopped: 'cancelled', skip_reason: 'cancelled' })).toBe(
      'Foi cancelada antes do fim.'
    );
    expect(
      note({ stopped: 'provider', skip_reason: 'provider_missing' })
    ).toContain('Cadastre em Configurações > Integrações.');
    expect(note({ stopped: null, skip_reason: 'nothing_new' })).toBe(
      'Não havia nada novo para ler.'
    );
  });

  it('names and sums up the replies to comments', () => {
    const row = {
      grouped: false,
      kind: 'comment_replies',
      status: 'ok',
      items_processed: 9,
      items_created: 7,
      failed: 1,
      stopped: 'network_disconnected',
    };

    expect(kindName(t, row.kind)).toBe('Respostas a comentários com IA');
    expect(rowSummary(t, row)).toBe('Publicou 7 respostas a comentários');
    expect(noteText(t, row)).toBe(
      'Parou antes do fim: a conexão com a Meta caiu. Reconecte a caixa. 1 resposta não foi publicada por causa de um erro.'
    );
    ['send_paused', 'network_permission', 'network_limit', 'no_answer'].forEach(
      stopped =>
        expect(noteText(t, { ...row, stopped })).toContain('Parou antes do fim')
    );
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

  it('says why a run stopped, what was left out and how to solve it', () => {
    const note = row => noteText(t, { status: 'ok', failed_calls: 0, ...row });

    expect(note({ stopped: 'payment_required' })).toBe(
      'Parou antes do fim: a conta no provedor de IA está sem crédito. Coloque crédito no site do provedor.'
    );
    expect(
      note({
        status: 'error',
        stopped: 'no_answer',
        error_code: 'timeout',
      })
    ).toBe(
      'Parou antes do fim: a IA não respondeu em 10 conversas seguidas. Motivo principal: O provedor demorou demais.'
    );
    expect(
      note({ failed: 1, failed_calls: 1, failure_code: 'unauthorized' })
    ).toBe(
      '1 conversa ficou sem leitura porque a IA não respondeu. 1 chamada com erro. Motivo principal: Key recusada pelo provedor.'
    );
    expect(note({ grouped: true })).toContain('Soma das chamadas');
    expect(note({})).toBe('');
  });

  it('tells what to do when the key is refused or there is no credit', () => {
    const text = error_code => errorText(t, { stopped: 'error', error_code });

    expect(text('unauthorized')).toBe(
      'Key recusada pelo provedor. Cadastre uma key válida em Configurações > Integrações.'
    );
    expect(text('payment_required')).toContain(
      'Coloque crédito no site do provedor.'
    );
    expect(text(null)).toBe('');
  });

  it('is partly done only when something was left out by a problem', () => {
    const partial = row => isPartial({ status: 'ok', ...row });

    expect(partial({ stopped: 'payment_required' })).toBe(true);
    expect(partial({ failed: 2 })).toBe(true);
    expect(partial({ without_score: { errors: 1 } })).toBe(true);
    expect(partial({ stopped: 'daily_limit' })).toBe(false);
    expect(partial({ stopped: 'cancelled' })).toBe(false);
    expect(partial({ failed_calls: 3 })).toBe(false);
    expect(partial({ status: 'error', failed: 2 })).toBe(false);
  });
});
