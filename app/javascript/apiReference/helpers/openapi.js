export const METHODS = ['get', 'post', 'put', 'patch', 'delete'];

export const slugify = text =>
  String(text)
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');

const follow = (doc, ref) =>
  ref
    .replace('#/', '')
    .split('/')
    .reduce((node, key) => node?.[key.replace(/~1/g, '/')], doc);

// The node a `$ref` points to; text next to the `$ref` wins.
export const resolve = (doc, node) => {
  if (!node?.$ref) return node;
  const { $ref, ...own } = node;
  return { ...resolve(doc, follow(doc, $ref)), ...own };
};

// A schema ready to show: references followed and `allOf` put together.
export const schemaOf = (doc, node) => {
  const schema = resolve(doc, node) || {};
  if (!schema.allOf) return schema;
  const { allOf, ...own } = schema;
  return allOf
    .map(part => schemaOf(doc, part))
    .reduce(
      (all, part) => ({
        ...part,
        ...all,
        properties: { ...part.properties, ...all.properties },
        required: [...(part.required || []), ...(all.required || [])],
      }),
      own
    );
};

const variants = schema => schema.oneOf || schema.anyOf;

export const typesOf = schema => {
  if (Array.isArray(schema.type)) return schema.type;
  if (schema.type) return [schema.type];
  if (schema.properties || schema.additionalProperties) return ['object'];
  return [];
};

const isType = (schema, type) => typesOf(schema).includes(type);

// The fields inside a schema: those of the object, of the items of a list or of the first variant.
export const childrenOf = (doc, node) => {
  const schema = schemaOf(doc, node);
  if (schema.properties) {
    return Object.entries(schema.properties).map(([name, field]) => ({
      name,
      field,
      required: (schema.required || []).includes?.(name) || false,
    }));
  }
  if (schema.items) return childrenOf(doc, schema.items);
  if (variants(schema)) return childrenOf(doc, variants(schema)[0]);
  if (
    schema.additionalProperties?.properties ||
    schema.additionalProperties?.$ref
  )
    return childrenOf(doc, schema.additionalProperties);
  return [];
};

const FORMATS = {
  date: '2026-01-15',
  'date-time': '2026-01-15T18:00:00Z',
  email: 'ana.souza@exemplo.com.br',
  uuid: '7b0f7c1e-6a51-4f0e-9d9a-0f3f5a1c2b3d',
};

const MAX_DEPTH = 7;

export const exampleOf = (doc, node, depth = 0) => {
  const schema = schemaOf(doc, node);
  if (schema.example !== undefined) return schema.example;
  if (schema.examples?.length) return schema.examples[0];
  if (schema.default !== undefined) return schema.default;
  if (schema.enum) return schema.enum[0];
  if (variants(schema)) return exampleOf(doc, variants(schema)[0], depth);
  if (depth > MAX_DEPTH) return null;
  if (schema.properties) {
    return Object.fromEntries(
      Object.entries(schema.properties).map(([name, field]) => [
        name,
        exampleOf(doc, field, depth + 1),
      ])
    );
  }
  if (isType(schema, 'array')) {
    const item = schema.items && exampleOf(doc, schema.items, depth + 1);
    return item === null || item === undefined ? [] : [item];
  }
  if (isType(schema, 'object')) return {};
  if (isType(schema, 'null') || !typesOf(schema).length) return null;
  if (isType(schema, 'boolean')) return true;
  if (isType(schema, 'integer') || isType(schema, 'number')) return 1;
  return FORMATS[schema.format] || 'texto';
};

const contentOf = (doc, content) => {
  const [type, media] = Object.entries(content || {})[0] || [];
  if (!type) return null;
  const named = Object.values(media.examples || {})[0];
  const given = media.example ?? resolve(doc, named)?.value;
  return {
    type,
    schema: media.schema,
    example: given ?? exampleOf(doc, media.schema),
    isFile: schemaOf(doc, media.schema).format === 'binary',
  };
};

const ACCESS = {
  userBearerAuth: 'USER',
  userApiKey: 'USER',
  agentBotBearerAuth: 'BOT',
  agentBotApiKey: 'BOT',
  platformAppBearerAuth: 'PLATFORM',
  platformAppApiKey: 'PLATFORM',
};

const accessOf = operation => [
  ...new Set(
    (operation.security || [])
      .flatMap(item => Object.keys(item))
      .map(name => ACCESS[name])
      .filter(Boolean)
  ),
];

const parametersOf = (doc, item, operation) => {
  const all = [...(item.parameters || []), ...(operation.parameters || [])].map(
    parameter => resolve(doc, parameter)
  );
  // The parameter of the operation wins over the one of the path.
  return [...new Map(all.map(one => [`${one.in}:${one.name}`, one])).values()];
};

const buildOperation = (doc, path, item, method) => {
  const operation = item[method];
  const body = resolve(doc, operation.requestBody);
  const bodyContent = contentOf(doc, body?.content);
  return {
    id: operation.operationId || slugify(`${method}-${path}`),
    method,
    path,
    tag: operation.tags?.[0],
    summary: operation.summary || path,
    description: operation.description || '',
    isNew: Boolean(operation['x-new']),
    adminOnly: operation['x-permission'] === 'administrator',
    module: operation['x-module'],
    access: accessOf(operation),
    parameters: parametersOf(doc, item, operation),
    body: bodyContent && { ...bodyContent, required: Boolean(body.required) },
    responses: Object.entries(operation.responses || {}).map(([code, raw]) => {
      const response = resolve(doc, raw);
      return {
        code,
        description: response.description || '',
        content: contentOf(doc, response.content),
      };
    }),
  };
};

export const operationsOf = doc =>
  Object.entries(doc.paths).flatMap(([path, item]) =>
    METHODS.filter(method => item[method]).map(method =>
      buildOperation(doc, path, item, method)
    )
  );

// Menu sections, each with its subjects and their operations.
export const menuOf = (doc, operations) =>
  (doc['x-tagGroups'] || []).map(group => ({
    name: group.name,
    subjects: group.tags.map(name => ({
      name,
      slug: slugify(name),
      description: doc.tags.find(tag => tag.name === name)?.description || '',
      operations: operations.filter(operation => operation.tag === name),
    })),
  }));

const searchText = operation =>
  slugify(
    `${operation.summary} ${operation.tag} ${operation.method} ${operation.path} ${operation.description}`
  );

// Every word must be in the route; matches in the name come first.
export const search = (operations, query) => {
  const words = slugify(query).split('-').filter(Boolean);
  if (!words.length) return [];
  return operations
    .filter(operation => {
      const text = searchText(operation);
      return words.every(word => text.includes(word));
    })
    .map(operation => {
      const name = slugify(`${operation.summary} ${operation.tag}`);
      return { operation, score: words.filter(w => name.includes(w)).length };
    })
    .sort((a, b) => b.score - a.score)
    .map(({ operation }) => operation);
};
