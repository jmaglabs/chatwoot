import { newBlock, newFlowModel, newScreen } from '../blocks';
import { validateFlowModel } from '../validator';

const field = (type, label, extra = {}) => ({
  ...newBlock(type),
  label,
  ...extra,
});
const page = (blocks, extra = {}) =>
  newScreen({ title: 'Dados', footerLabel: 'Enviar', blocks, ...extra });
const codes = model =>
  validateFlowModel(model).map(issue => [issue.code, issue.target]);

describe('validateFlowModel', () => {
  it('accepts a page within every Meta limit', () => {
    const model = {
      screens: [
        page(
          [
            { ...newBlock('heading'), text: 'a'.repeat(80) },
            { ...newBlock('text'), text: 'a'.repeat(4096) },
            field('shortText', 'a'.repeat(20), { helper: 'a'.repeat(80) }),
            field('date', 'a'.repeat(40)),
            field('optIn', 'a'.repeat(120)),
            {
              ...field('singleChoice', 'a'.repeat(30)),
              helper: 'a'.repeat(300),
              options: Array.from({ length: 20 }, (_, i) => ({
                key: `o${i}`,
                title: `${i}`.padEnd(30, 'x'),
              })),
            },
          ],
          { footerLabel: 'a'.repeat(35) }
        ),
      ],
    };
    expect(validateFlowModel(model)).toEqual([]);
  });

  it('points to each text longer than Meta allows, with max and count', () => {
    const heading = { ...newBlock('heading'), text: 'a'.repeat(81) };
    const input = field('email', 'Qual é o seu e-mail?!', {
      helper: 'a'.repeat(81),
    });
    const date = field('date', 'a'.repeat(41));
    const choice = {
      ...field('multiChoice', 'a'.repeat(31)),
      helper: 'a'.repeat(301),
      options: [
        { key: 'x', title: 'ok' },
        { key: 'y', title: 'a'.repeat(31) },
      ],
    };
    const optIn = field('optIn', 'a'.repeat(121));
    const model = {
      screens: [
        page([heading, input, date, choice, optIn], {
          footerLabel: 'a'.repeat(36),
        }),
      ],
    };
    const issues = validateFlowModel(model);
    expect(issues.map(issue => [issue.code, issue.target])).toEqual([
      ['TOO_LONG', 'footer'],
      ['TOO_LONG', 'text'],
      ['TOO_LONG', 'label'],
      ['TOO_LONG', 'helper'],
      ['TOO_LONG', 'label'],
      ['TOO_LONG', 'label'],
      ['TOO_LONG', 'helper'],
      ['TOO_LONG', 'option-y'],
      ['TOO_LONG', 'label'],
    ]);
    expect(issues[0].params).toEqual({ max: 35, count: 36 });
    expect(issues[2]).toMatchObject({
      blockKey: input.key,
      params: { max: 20, count: 21 },
    });
    expect(issues[7].params).toEqual({ number: 2, max: 30, count: 31 });
  });

  it('limits options, images, consent boxes and blocks per page', () => {
    const choice = {
      ...field('singleChoice', 'Cor'),
      options: Array.from({ length: 21 }, (_, i) => ({
        key: `o${i}`,
        title: `Cor ${i}`,
      })),
    };
    const images = Array.from({ length: 4 }, () => ({
      ...newBlock('image'),
      src: 'iVBOR',
    }));
    const optIns = Array.from({ length: 6 }, () => field('optIn', 'Aceito'));
    expect(codes({ screens: [page([choice, ...images, ...optIns])] })).toEqual([
      ['TOO_MANY_IMAGES', 'blocks'],
      ['TOO_MANY_OPTINS', 'blocks'],
      ['OPTIONS_TOO_MANY', 'options'],
    ]);

    const many = Array.from({ length: 50 }, () => ({
      ...newBlock('text'),
      text: 'Oi',
    }));
    expect(codes({ screens: [page(many)] })).toEqual([
      ['TOO_MANY_BLOCKS', 'blocks'],
    ]);
  });

  it('does not let two fields fill the same contact name, e-mail or phone', () => {
    const first = { ...field('shortText', 'Nome'), saveTo: 'name' };
    const second = { ...field('shortText', 'Apelido'), saveTo: 'name' };
    const city = {
      ...field('shortText', 'Cidade'),
      saveTo: 'custom_attribute:c',
    };
    const other = {
      ...field('shortText', 'Bairro'),
      saveTo: 'custom_attribute:c',
    };
    const issues = validateFlowModel({
      screens: [page([first, city]), page([second, other])],
    });
    expect(issues).toEqual([
      expect.objectContaining({
        code: 'SAVE_TO_TWICE',
        blockKey: second.key,
        target: 'saveTo',
        params: { field: 'Nome' },
      }),
    ]);
  });

  it('still reports empty texts before their length', () => {
    const model = newFlowModel({ title: ' ', footerLabel: '' });
    model.screens[0].blocks = [field('shortText', '')];
    expect(codes(model)).toEqual([
      ['PAGE_TITLE_EMPTY', 'title'],
      ['FOOTER_EMPTY', 'footer'],
      ['LABEL_EMPTY', 'label'],
    ]);
  });
});
