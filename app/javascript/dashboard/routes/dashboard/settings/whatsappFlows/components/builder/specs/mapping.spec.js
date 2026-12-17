import { newBlock, newFlowModel } from '../blocks';
import { applyMapping, contactFieldsFor, modelMapping } from '../mapping';

const model = () => {
  const flow = newFlowModel({
    title: 'Dados',
    blocks: [
      { ...newBlock('shortText'), name: 'nome', saveTo: 'name' },
      { ...newBlock('email'), name: 'e_mail', saveTo: '' },
      { ...newBlock('date'), name: 'data', saveTo: 'custom_attribute:nasc' },
      newBlock('heading'),
    ],
  });
  return flow;
};

describe('where the answers go on the contact', () => {
  it('offers name, e-mail and phone only to fields that fit them', () => {
    expect(contactFieldsFor('shortText')).toEqual(['name', 'email', 'phone']);
    expect(contactFieldsFor('email')).toEqual(['email']);
    expect(contactFieldsFor('phone')).toEqual(['phone']);
    expect(contactFieldsFor('number')).toEqual(['phone']);
    expect(contactFieldsFor('date')).toEqual([]);
    expect(contactFieldsFor('singleChoice')).toEqual([]);
  });

  it('turns the saved fields into the contact mapping', () => {
    expect(modelMapping(model())).toEqual({
      nome: 'name',
      data: 'custom_attribute:nasc',
    });
  });

  it('puts a saved mapping back on the imported fields', () => {
    const imported = model();
    imported.screens[0].blocks.forEach(block => {
      delete block.saveTo;
    });
    applyMapping(imported, { e_mail: 'email', gone: 'name' });
    expect(imported.screens[0].blocks.map(block => block.saveTo)).toEqual([
      undefined,
      'email',
      undefined,
      undefined,
    ]);
  });
});
