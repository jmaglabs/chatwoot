/* eslint-disable no-template-curly-in-string */
import en from 'dashboard/i18n/locale/en/whatsappFlows.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/whatsappFlows.json';
import { FLOW_CATEGORIES } from '../../helpers';
import { TEMPLATES, templateModel } from '../templates';
import { validateFlowModel } from '../validator';
import { generateFlowJson } from '../generator';

// Plain lookup of a key in the locale file (template texts have no params).
const translator = messages => key => {
  const value = key
    .split('.')
    .reduce((node, part) => (node ? node[part] : undefined), messages);
  if (typeof value !== 'string') throw new Error(`Missing text: ${key}`);
  return value;
};

const LOCALES = { en, pt_BR: ptBR };

describe('ready templates', () => {
  it('has the five templates the user asked for, each with a Meta category', () => {
    expect(TEMPLATES.map(item => item.id)).toEqual([
      'SIGN_UP',
      'APPOINTMENT_BOOKING',
      'SURVEY',
      'CONTACT_US',
      'LEAD_GENERATION',
    ]);
    TEMPLATES.forEach(item => expect(FLOW_CATEGORIES).toContain(item.category));
  });

  Object.entries(LOCALES).forEach(([locale, messages]) => {
    it(`passes every Meta limit and has every text in ${locale}`, () => {
      const t = translator(messages);
      TEMPLATES.forEach(({ id }) => {
        const model = templateModel(id, t);
        expect(validateFlowModel(model)).toEqual([]);
        expect(t(`WHATSAPP_FLOWS.BUILDER.TEMPLATES.${id}.NAME`)).toBeTruthy();
        expect(t(`WHATSAPP_FLOWS.BUILDER.TEMPLATES.${id}.HINT`)).toBeTruthy();
      });
    });
  });

  it('saves the name, e-mail and phone answers on the contact', () => {
    const t = translator(en);
    const saved = id =>
      templateModel(id, t)
        .screens.flatMap(screen => screen.blocks)
        .filter(block => block.saveTo)
        .map(block => [block.type, block.saveTo]);
    expect(saved('SIGN_UP')).toEqual([
      ['shortText', 'name'],
      ['email', 'email'],
      ['phone', 'phone'],
    ]);
    expect(saved('LEAD_GENERATION')).toEqual([
      ['shortText', 'name'],
      ['phone', 'phone'],
      ['email', 'email'],
    ]);
    expect(saved('SURVEY')).toEqual([]);
  });

  it('becomes a static Flow that ends on the last page with every answer', () => {
    const t = translator(ptBR);
    const json = generateFlowJson(templateModel('LEAD_GENERATION', t));
    expect(json.screens.map(screen => screen.id)).toEqual(['TELA_A', 'TELA_B']);
    const [first, last] = json.screens;
    const footer = screen => screen.layout.children.at(-1);
    expect(footer(first)['on-click-action']).toEqual({
      name: 'navigate',
      next: { type: 'screen', name: 'TELA_B' },
      payload: {},
    });
    expect(last).toMatchObject({ terminal: true, success: true });
    expect(footer(last)['on-click-action'].payload).toEqual({
      nome: '${screen.TELA_A.form.nome}',
      whatsapp: '${screen.TELA_A.form.whatsapp}',
      e_mail: '${screen.TELA_A.form.e_mail}',
      empresa: '${screen.TELA_A.form.empresa}',
      o_que_voce_procura: '${form.o_que_voce_procura}',
      quando_quer_comecar: '${form.quando_quer_comecar}',
      aceito_ser_contatado_pela_equipe:
        '${form.aceito_ser_contatado_pela_equipe}',
    });
    const interest = last.layout.children[0];
    expect(interest).toMatchObject({
      type: 'CheckboxGroup',
      label: 'O que você procura?',
      required: true,
      'data-source': [
        { id: 'conhecer_os_planos', title: 'Conhecer os planos' },
        { id: 'falar_com_um_consultor', title: 'Falar com um consultor' },
        { id: 'receber_materiais', title: 'Receber materiais' },
      ],
    });
    // Optional fields stay optional.
    expect(first.layout.children[3]).toEqual({
      type: 'TextInput',
      name: 'e_mail',
      label: 'E-mail',
      'input-type': 'email',
    });
  });
});
