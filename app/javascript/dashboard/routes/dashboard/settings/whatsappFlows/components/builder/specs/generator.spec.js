/* eslint-disable no-template-curly-in-string */
// Flow JSON references such as "${form.name}" are plain strings here.
import { newBlock, newFlowModel, newScreen } from '../blocks';
import { assignIdentifiers, generateFlowJson, slugify } from '../generator';
import { importFlowJson } from '../importer';

const block = (type, fields) => ({ ...newBlock(type), ...fields });

const twoPageModel = () => ({
  screens: [
    newScreen({
      title: 'Seus dados',
      footerLabel: 'Continuar',
      blocks: [
        block('heading', { text: 'Cadastro' }),
        block('shortText', { label: 'Nome completo', helper: 'Como no RG' }),
        block('email', { label: 'E-mail' }),
      ],
    }),
    newScreen({
      title: 'Preferências',
      footerLabel: 'Enviar',
      blocks: [
        block('singleChoice', {
          label: 'Como nos conheceu?',
          options: [
            { key: 'a', id: '', title: 'Instagram' },
            { key: 'b', id: '', title: 'Indicação' },
          ],
        }),
        block('optIn', { label: 'Aceito os termos', required: true }),
      ],
    }),
  ],
});

describe('slugify', () => {
  it('keeps letters and numbers, without accents', () => {
    expect(slugify('Seu e-mail', 'campo')).toBe('seu_e_mail');
    expect(slugify('Preferências 2', 'campo')).toBe('preferencias_2');
    expect(slugify('2 vias', 'campo')).toBe('campo_2_vias');
    expect(slugify('!!!', 'campo')).toBe('campo');
  });
});

describe('generateFlowJson', () => {
  it('builds a static Flow JSON (navigate to the next page, complete on the last)', () => {
    const json = generateFlowJson(twoPageModel());

    expect(json.version).toBe('7.3');
    expect(json.routing_model).toBeUndefined();
    expect(json.data_api_version).toBeUndefined();
    expect(json.screens.map(screen => screen.id)).toEqual(['TELA_A', 'TELA_B']);
    expect(json.screens[0].terminal).toBeUndefined();
    expect(json.screens[1]).toMatchObject({ terminal: true, success: true });

    const [first, second] = json.screens.map(screen => screen.layout);
    expect(first.type).toBe('SingleColumnLayout');
    expect(first.children).toEqual([
      { type: 'TextHeading', text: 'Cadastro' },
      {
        type: 'TextInput',
        name: 'nome_completo',
        label: 'Nome completo',
        required: true,
        'input-type': 'text',
        'helper-text': 'Como no RG',
      },
      {
        type: 'TextInput',
        name: 'e_mail',
        label: 'E-mail',
        required: true,
        'input-type': 'email',
      },
      // Same shape as the "navigate" example of Meta's Flow JSON reference.
      {
        type: 'Footer',
        label: 'Continuar',
        'on-click-action': {
          name: 'navigate',
          next: { type: 'screen', name: 'TELA_B' },
          payload: {},
        },
      },
    ]);
    expect(second.children[0]).toEqual({
      type: 'RadioButtonsGroup',
      name: 'como_nos_conheceu',
      label: 'Como nos conheceu?',
      required: true,
      'data-source': [
        { id: 'instagram', title: 'Instagram' },
        { id: 'indicacao', title: 'Indicação' },
      ],
    });
    expect(second.children[1]).toEqual({
      type: 'OptIn',
      name: 'aceito_os_termos',
      label: 'Aceito os termos',
      required: true,
    });
    // Same shape as the "complete" example: every answer in the payload.
    expect(second.children[2]).toEqual({
      type: 'Footer',
      label: 'Enviar',
      'on-click-action': {
        name: 'complete',
        payload: {
          nome_completo: '${screen.TELA_A.form.nome_completo}',
          e_mail: '${screen.TELA_A.form.e_mail}',
          como_nos_conheceu: '${form.como_nos_conheceu}',
          aceito_os_termos: '${form.aceito_os_termos}',
        },
      },
    });
  });

  it('maps every block to its Meta component', () => {
    const model = newFlowModel({ title: 'Uma', footerLabel: 'Enviar' });
    model.screens[0].blocks = [
      block('text', { text: 'Olá' }),
      block('image', { src: 'aGVsbG8=', altText: 'Logo', height: 120 }),
      block('longText', { label: 'Mensagem', required: false }),
      block('phone', { label: 'Telefone' }),
      block('number', { label: 'Idade' }),
      block('date', { label: 'Data', helper: 'Escolha um dia' }),
      block('multiChoice', {
        label: 'Serviços',
        helper: 'Marque quantos quiser',
        options: [{ key: 'x', id: '', title: 'Corte' }],
      }),
    ];
    const children = generateFlowJson(model).screens[0].layout.children;

    expect(children.map(child => child.type)).toEqual([
      'TextBody',
      'Image',
      'TextArea',
      'TextInput',
      'TextInput',
      'DatePicker',
      'CheckboxGroup',
      'Footer',
    ]);
    expect(children[1]).toEqual({
      type: 'Image',
      src: 'aGVsbG8=',
      height: 120,
      'scale-type': 'contain',
      'alt-text': 'Logo',
    });
    expect(children[2]).toEqual({
      type: 'TextArea',
      name: 'mensagem',
      label: 'Mensagem',
    });
    expect(children[3]['input-type']).toBe('phone');
    expect(children[4]['input-type']).toBe('number');
    expect(children[5]['helper-text']).toBe('Escolha um dia');
    expect(children[6].description).toBe('Marque quantos quiser');
  });

  it('gives unique names and keeps names already saved', () => {
    const model = newFlowModel({ title: 'A', footerLabel: 'Enviar' });
    model.screens[0].blocks = [
      block('shortText', { label: 'Nome', name: 'nome_cliente' }),
      block('shortText', { label: 'Nome' }),
      block('shortText', { label: 'Nome' }),
    ];
    assignIdentifiers(model);
    expect(model.screens[0].blocks.map(item => item.name)).toEqual([
      'nome_cliente',
      'nome',
      'nome_2',
    ]);
  });

  it('does not change the model it reads', () => {
    const model = twoPageModel();
    generateFlowJson(model);
    expect(model.screens[0].id).toBe('');
    expect(model.screens[0].blocks[1].name).toBe('');
  });
});

describe('importFlowJson', () => {
  it('reads back what the editor writes (round trip)', () => {
    const json = generateFlowJson(twoPageModel());
    const { model, reason } = importFlowJson(JSON.stringify(json));

    expect(reason).toBeNull();
    expect(model.screens.map(screen => screen.title)).toEqual([
      'Seus dados',
      'Preferências',
    ]);
    expect(generateFlowJson(model)).toEqual(json);
  });

  it('follows the navigate actions for the page order', () => {
    const json = generateFlowJson(twoPageModel());
    json.screens.reverse();
    const { model } = importFlowJson(json);
    expect(model.screens.map(screen => screen.id)).toEqual([
      'TELA_A',
      'TELA_B',
    ]);
  });

  it('accepts the Form wrapper of older versions and subheadings', () => {
    const { model, reason } = importFlowJson({
      version: '3.1',
      screens: [
        {
          id: 'FORM_SCREEN',
          title: 'Contato',
          terminal: true,
          data: {},
          layout: {
            type: 'SingleColumnLayout',
            children: [
              {
                type: 'Form',
                name: 'form',
                children: [
                  { type: 'TextSubheading', text: 'Fale conosco' },
                  { type: 'TextInput', name: 'first_name', label: 'Nome' },
                  {
                    type: 'Footer',
                    label: 'Enviar',
                    'on-click-action': {
                      name: 'complete',
                      payload: { first_name: '${form.first_name}' },
                    },
                  },
                ],
              },
            ],
          },
        },
      ],
    });

    expect(reason).toBeNull();
    const [heading, input] = model.screens[0].blocks;
    expect(heading).toMatchObject({
      type: 'heading',
      variant: 'TextSubheading',
    });
    expect(input).toMatchObject({ type: 'shortText', name: 'first_name' });
  });

  it.each([
    [
      'endpoint',
      {
        version: '7.3',
        data_api_version: '3.0',
        routing_model: {},
        screens: [],
      },
    ],
    ['invalid', '{ not json'],
  ])('refuses Flows the editor cannot rewrite (%s)', (reason, input) => {
    expect(importFlowJson(input)).toEqual({ model: null, reason });
  });

  it('refuses dynamic texts, unknown components and extra properties', () => {
    const base = () => generateFlowJson(twoPageModel());

    const dynamic = base();
    dynamic.screens[0].layout.children[0].text = '${data.title}';
    expect(importFlowJson(dynamic).reason).toBe('dynamic');

    const unknown = base();
    unknown.screens[0].layout.children.unshift({
      type: 'EmbeddedLink',
      text: 'Site',
    });
    expect(importFlowJson(unknown).reason).toBe('component');

    const extra = base();
    extra.screens[0].layout.children[1]['max-chars'] = 10;
    expect(importFlowJson(extra).reason).toBe('property');

    const payload = base();
    payload.screens[1].layout.children[2]['on-click-action'].payload = {
      other_key: '${form.aceito_os_termos}',
    };
    expect(importFlowJson(payload).reason).toBe('payload');
  });
});
