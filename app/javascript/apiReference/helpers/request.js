const isFile = value => typeof File !== 'undefined' && value instanceof File;
const hasValue = value => value !== undefined && value !== null && value !== '';

export const TOKEN_PLACEHOLDER = 'SEU_TOKEN';

// The text a parameter starts with in the samples and in the test form.
export const parameterSample = parameter => {
  const { schema = {}, example } = parameter;
  const value = example ?? schema.example ?? schema.default ?? schema.enum?.[0];
  if (Array.isArray(value)) return String(value[0] ?? '');
  if (hasValue(value)) return String(value);
  return ['integer', 'number'].includes(schema.type) ? '1' : '';
};

export const buildUrl = (operation, base, values) => {
  const path = operation.path.replace(/\{(\w+)\}/g, (placeholder, name) =>
    hasValue(values[name]) ? encodeURIComponent(values[name]) : placeholder
  );
  const query = operation.parameters
    .filter(
      ({ in: place, name }) => place === 'query' && hasValue(values[name])
    )
    .map(
      ({ name }) => `${encodeURI(name)}=${encodeURIComponent(values[name])}`
    );
  return `${base.replace(/\/$/, '')}${path}${query.length ? `?${query.join('&')}` : ''}`;
};

// Parameters a sample call shows: the ones in the address and the required ones of the query.
export const sampleValues = operation =>
  Object.fromEntries(
    operation.parameters
      .filter(one => one.in === 'path' || (one.in === 'query' && one.required))
      .map(one => [one.name, parameterSample(one) || one.name.toUpperCase()])
  );

const isMultipart = body => body?.type === 'multipart/form-data';

const shellQuote = text => `'${String(text).replace(/'/g, "'\\''")}'`;

const formEntries = example =>
  Object.entries(example || {}).flatMap(([name, value]) => {
    if (Array.isArray(value)) return value.map(item => [`${name}[]`, item]);
    if (value && typeof value === 'object') return [];
    return [[name, value]];
  });

export const curlSample = (operation, base) => {
  const { method, body, access } = operation;
  const lines = [
    `curl ${shellQuote(buildUrl(operation, base, sampleValues(operation)))}`,
  ];
  if (method !== 'get') lines.push(`-X ${method.toUpperCase()}`);
  if (access.length)
    lines.push(`-H 'Authorization: Bearer ${TOKEN_PLACEHOLDER}'`);
  if (isMultipart(body)) {
    formEntries(body.example).forEach(([name, value]) =>
      lines.push(`-F ${shellQuote(`${name}=${value}`)}`)
    );
  } else if (body) {
    lines.push("-H 'Content-Type: application/json'");
    lines.push(`-d ${shellQuote(JSON.stringify(body.example, null, 2))}`);
  }
  return lines.join(' \\\n  ');
};

const indent = (text, spaces) => text.replace(/\n/g, `\n${' '.repeat(spaces)}`);

export const javascriptSample = (operation, base) => {
  const { method, body, access, responses } = operation;
  const url = buildUrl(operation, base, sampleValues(operation));
  const headers = [];
  if (access.length)
    headers.push(`    Authorization: 'Bearer ${TOKEN_PLACEHOLDER}',`);
  if (body && !isMultipart(body))
    headers.push("    'Content-Type': 'application/json',");

  const options = [];
  if (method !== 'get') options.push(`  method: '${method.toUpperCase()}',`);
  if (headers.length) options.push('  headers: {', ...headers, '  },');

  const before = [];
  if (isMultipart(body)) {
    before.push('const dados = new FormData();');
    formEntries(body.example).forEach(([name, value]) =>
      before.push(`dados.append('${name}', ${JSON.stringify(value)});`)
    );
    before.push('');
    options.push('  body: dados,');
  } else if (body) {
    const json = indent(JSON.stringify(body.example, null, 2), 2);
    options.push(`  body: JSON.stringify(${json}),`);
  }

  const call = options.length
    ? [`const resposta = await fetch('${url}', {`, ...options, '});']
    : [`const resposta = await fetch('${url}');`];
  const good = responses.find(({ code }) => code.startsWith('2'));
  const reader = good?.content?.isFile ? 'blob' : 'json';
  const after = good?.content
    ? [
        `const resultado = await resposta.${reader}();`,
        'console.log(resultado);',
      ]
    : ['console.log(resposta.status);'];
  return [...before, ...call, ...after].join('\n');
};

// Sends the test call to this same server. The token goes only in its header: no cookie and no storage.
export const sendRequest = async ({ operation, base, values, token, body }) => {
  const headers = { Accept: 'application/json' };
  if (operation.access.length && token)
    headers.Authorization = `Bearer ${token}`;
  let payload;
  if (isMultipart(operation.body)) {
    payload = new FormData();
    Object.entries(body || {}).forEach(([name, value]) => {
      if (isFile(value) || hasValue(value)) payload.append(name, value);
    });
  } else if (operation.body && body?.trim()) {
    headers['Content-Type'] = 'application/json';
    payload = body;
  }

  const startedAt = performance.now();
  const response = await fetch(buildUrl(operation, base, values), {
    method: operation.method.toUpperCase(),
    headers,
    body: payload,
    credentials: 'omit',
    referrerPolicy: 'no-referrer',
  });
  const type = response.headers.get('content-type') || '';
  const isText = !type || /json|text|xml|csv/.test(type);
  const result = {
    status: response.status,
    ok: response.ok,
    time: Math.round(performance.now() - startedAt),
    type,
  };
  if (!isText) return { ...result, file: await response.blob() };

  const text = await response.text();
  try {
    return { ...result, text: JSON.stringify(JSON.parse(text), null, 2) };
  } catch {
    return { ...result, text };
  }
};
