import {
  languageLabel,
  rankTemplates,
  readableName,
  searchTemplates,
  splitMostUsed,
  textSegments,
  variableExamples,
  variableLabel,
} from '../helpers';

const template = (name, body = '', extra = {}) => ({
  name,
  language: 'pt_BR',
  components: [{ type: 'BODY', text: body }],
  ...extra,
});
const names = items => items.map(item => (item.template || item).name);

describe('templatePicker helpers', () => {
  describe('rankTemplates', () => {
    const templates = ['zebra', 'antigo', 'raro', 'campeao', 'abacate'].map(
      name => template(name)
    );
    const usage = [
      { name: 'raro', language: 'pt_BR', recent_count: 1, total_count: 900 },
      { name: 'campeao', language: 'pt_BR', recent_count: 9, total_count: 9 },
      { name: 'antigo', language: 'pt_BR', recent_count: 0, total_count: 50 },
    ];

    it('puts the recent uses first, then the whole history, then the name', () => {
      expect(names(rankTemplates(templates, usage))).toEqual([
        'campeao',
        'raro',
        'antigo',
        'abacate',
        'zebra',
      ]);
    });

    it('is alphabetical without counts', () => {
      expect(names(rankTemplates(templates))).toEqual([
        'abacate',
        'antigo',
        'campeao',
        'raro',
        'zebra',
      ]);
    });

    it('counts each language of a template on its own', () => {
      const [first, second] = rankTemplates(
        [
          template('oi', '', { language: 'en' }),
          template('oi', '', { language: 'pt_BR' }),
        ],
        [{ name: 'oi', language: 'pt_BR', recent_count: 2, total_count: 2 }]
      );

      expect(first).toMatchObject({ recent: 2, total: 2 });
      expect(first.template.language).toBe('pt_BR');
      expect(second).toMatchObject({ recent: 0, total: 0 });
    });
  });

  describe('splitMostUsed', () => {
    const ranked = totals =>
      totals.map((total, index) => ({ template: { name: index }, total }));

    it('keeps four at most and repeats none', () => {
      const { mostUsed, others } = splitMostUsed(ranked([9, 8, 7, 6, 5, 0]));

      expect(names(mostUsed)).toEqual([0, 1, 2, 3]);
      expect(names(others)).toEqual([4, 5]);
    });

    it('leaves out the ones that were never sent', () => {
      const { mostUsed, others } = splitMostUsed(ranked([3, 0, 0]));

      expect(names(mostUsed)).toEqual([0]);
      expect(names(others)).toEqual([1, 2]);
    });
  });

  describe('searchTemplates', () => {
    const templates = [
      template('solicitacao_pagamento', 'Olá *{{1}}*, sua *mensalidade* vence'),
      template('aviso', 'Código de verificação'),
      template('botoes', 'Oi', {
        components: [
          { type: 'BODY', text: 'Oi' },
          { type: 'BUTTONS', buttons: [{ type: 'URL', text: 'Ver ofertas' }] },
        ],
      }),
    ];
    const search = query => names(searchTemplates(templates, query));

    it('finds by name, with spaces or underscores', () => {
      expect(search('solicitação pagamento')).toEqual([
        'solicitacao_pagamento',
      ]);
      expect(search('solicitacao_pag')).toEqual(['solicitacao_pagamento']);
    });

    it('finds by text, without accents or case', () => {
      expect(search('CODIGO')).toEqual(['aviso']);
      expect(search('vence mensalidade')).toEqual(['solicitacao_pagamento']);
      expect(search('ofertas')).toEqual(['botoes']);
    });

    it('returns everything for an empty search and nothing for a miss', () => {
      expect(search('  ')).toHaveLength(3);
      expect(search('zzz')).toEqual([]);
    });
  });

  it('writes the technical name as text', () => {
    expect(readableName('lembrete_de_consulta')).toBe('Lembrete de consulta');
    expect(readableName('')).toBe('');
  });

  it('splits the text in styled pieces and variables', () => {
    expect(textSegments('Olá *{{1}}*, até {{dia}}', { dia: 'hoje' })).toEqual([
      { text: 'Olá ', style: '' },
      { text: '', style: 'bold', variable: '1' },
      { text: ', até ', style: '' },
      { text: 'hoje', style: '', variable: 'dia' },
    ]);
  });

  it('names the variables', () => {
    const t = (key, { number }) => `campo ${number}`;

    expect(variableLabel(t, '2')).toBe('campo 2');
    expect(variableLabel(t, 'nome_cliente')).toBe('nome cliente');
  });

  it('reads the samples of numbered and named variables', () => {
    expect(
      variableExamples({ example: { body_text: [['Ana', 'hoje']] } })
    ).toEqual({ 1: 'Ana', 2: 'hoje' });
    expect(
      variableExamples({
        example: {
          body_text_named_params: [{ param_name: 'nome', example: 'Ana' }],
        },
      })
    ).toEqual({ nome: 'Ana' });
    expect(variableExamples(undefined)).toEqual({});
  });

  it('shows the country only when the template has a twin', () => {
    const br = template('oi');
    const pt = template('oi', '', { language: 'pt_PT' });

    expect(languageLabel(br, 'pt_BR', [br])).toBe('Português');
    expect(languageLabel(br, 'pt_BR', [br, pt])).toBe('Português (Brasil)');
  });
});
