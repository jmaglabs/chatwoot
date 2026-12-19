import { exampleOf, menuOf, operationsOf, schemaOf, search } from '../openapi';

const doc = {
  tags: [{ name: 'Funis', description: 'Funis de venda' }],
  'x-tagGroups': [{ name: 'CRM', tags: ['Funis'] }],
  components: {
    schemas: {
      base: { type: 'object', properties: { id: { type: 'integer' } } },
      funnel: {
        allOf: [
          { $ref: '#/components/schemas/base' },
          { properties: { name: { type: 'string', example: 'Vendas' } } },
        ],
      },
    },
  },
  paths: {
    '/funis/{id}': {
      parameters: [{ name: 'id', in: 'path', schema: { type: 'integer' } }],
      get: {
        tags: ['Funis'],
        operationId: 'ver-funil',
        summary: 'Ver funil',
        description: 'Mostra as etapas',
        'x-new': true,
        'x-permission': 'administrator',
        'x-module': 'crm_funnels',
        security: [{ userBearerAuth: [] }, { userApiKey: [] }],
        responses: {
          200: {
            description: 'Certo',
            content: {
              'application/json': {
                schema: { $ref: '#/components/schemas/funnel' },
              },
            },
          },
        },
      },
      delete: { tags: ['Funis'], summary: 'Excluir funil', security: [] },
    },
  },
};

describe('openapi', () => {
  it('puts references and allOf together', () => {
    expect(
      Object.keys(
        schemaOf(doc, { $ref: '#/components/schemas/funnel' }).properties
      ).sort()
    ).toEqual(['id', 'name']);
  });

  it('makes an example from the schema', () => {
    expect(exampleOf(doc, { $ref: '#/components/schemas/funnel' })).toEqual({
      id: 1,
      name: 'Vendas',
    });
    expect(
      exampleOf(doc, { type: 'array', items: { type: 'boolean' } })
    ).toEqual([true]);
  });

  it('reads who can use a route', () => {
    const [get, remove] = operationsOf(doc);

    expect(get).toMatchObject({
      id: 'ver-funil',
      isNew: true,
      adminOnly: true,
      module: 'crm_funnels',
      access: ['USER'],
    });
    expect(get.parameters.map(({ name }) => name)).toEqual(['id']);
    expect(remove).toMatchObject({
      id: 'delete-funis-id',
      access: [],
      adminOnly: false,
    });
  });

  it('groups the routes by subject', () => {
    const [group] = menuOf(doc, operationsOf(doc));

    expect(group.name).toBe('CRM');
    expect(group.subjects[0]).toMatchObject({ name: 'Funis', slug: 'funis' });
    expect(group.subjects[0].operations).toHaveLength(2);
  });

  it('finds routes by any word, without accents, with the name first', () => {
    const operations = operationsOf(doc);

    expect(search(operations, 'FÚNIL etapas').map(({ id }) => id)).toEqual([
      'ver-funil',
    ]);
    expect(search(operations, 'excluir')[0].method).toBe('delete');
    expect(search(operations, 'inexistente')).toEqual([]);
  });
});
