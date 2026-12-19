import {
  buildTool,
  emptyParameter,
  emptyTool,
  formFromTool,
  mcpParams,
  placeholdersIn,
  testArguments,
  toolProblem,
  toolStepText,
} from '../tools';

const t = (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key);

const form = (overrides = {}) => ({
  ...emptyTool(),
  name: ' Consultar pedido ',
  description: ' Busca o pedido pelo número. ',
  url: 'https://api.example.com/pedidos/{{pedido_id}}',
  secret: ' segredo-ficticio ',
  parameters: [{ ...emptyParameter(), name: 'pedido_id', required: true }],
  ...overrides,
});

describe('tools of other systems', () => {
  describe('buildTool', () => {
    it('trims the texts and sends the secret only when typed', () => {
      expect(buildTool(form())).toEqual({
        kind: 'http',
        name: 'Consultar pedido',
        description: 'Busca o pedido pelo número.',
        http_method: 'GET',
        url: 'https://api.example.com/pedidos/{{pedido_id}}',
        auth_type: 'bearer',
        auth_header_name: null,
        parameters: [
          {
            name: 'pedido_id',
            type: 'string',
            required: true,
            description: '',
          },
        ],
        body_template: '',
        secret: 'segredo-ficticio',
      });
      expect(buildTool(form({ secret: '  ' }))).not.toHaveProperty('secret');
      expect(buildTool(form({ auth_type: 'none' }))).not.toHaveProperty(
        'secret'
      );
    });

    it('keeps the body only for methods with a body', () => {
      const body = '{"pedido": "{{pedido_id}}"}';
      expect(buildTool(form({ body_template: body })).body_template).toBe('');
      expect(
        buildTool(form({ http_method: 'POST', body_template: body }))
          .body_template
      ).toBe(body);
    });

    it('sends the header name only for header auth and skips blank rows', () => {
      const tool = buildTool(
        form({
          auth_type: 'header',
          auth_header_name: ' X-Api-Key ',
          parameters: [{ ...emptyParameter(), name: ' ' }],
        })
      );
      expect(tool.auth_header_name).toBe('X-Api-Key');
      expect(tool.parameters).toEqual([]);
    });
  });

  it('opens a saved tool with a blank secret', () => {
    const opened = formFromTool({
      name: 'Pedido',
      http_method: 'POST',
      auth_type: 'bearer',
      has_secret: true,
      secret_hint: 'cdef',
      parameters: [{ name: 'cpf', type: 'string', required: 1 }],
    });
    expect(opened.secret).toBe('');
    expect(opened.parameters[0]).toMatchObject({
      name: 'cpf',
      required: true,
      description: '',
    });
  });

  it('finds the placeholders of a text', () => {
    expect(placeholdersIn('/a/{{ pedido_id }}/b/{{cpf}}/{{Bad}}')).toEqual([
      'pedido_id',
      'cpf',
    ]);
  });

  describe('toolProblem', () => {
    it.each([
      [{ name: ' ' }, 'NAME'],
      [{ description: '' }, 'DESCRIPTION'],
      [{ url: 'ftp://api.example.com' }, 'URL'],
      [{ parameters: [{ ...emptyParameter(), name: '1x' }] }, 'PARAMETER_NAME'],
      [
        {
          parameters: [
            { ...emptyParameter(), name: 'pedido_id' },
            { ...emptyParameter(), name: 'pedido_id' },
          ],
        },
        'PARAMETER_TAKEN',
      ],
      [{ http_method: 'POST', body_template: '{nope' }, 'BODY'],
      [{ url: 'https://api.example.com/{{cpf}}' }, 'PLACEHOLDER'],
      [{ auth_type: 'header' }, 'HEADER'],
      [{ secret: '' }, 'SECRET'],
    ])('%j is %s', (overrides, problem) => {
      expect(toolProblem(form(overrides))).toBe(problem);
    });

    it('accepts a good tool, and a saved secret in place of a typed one', () => {
      expect(toolProblem(form())).toBe('');
      expect(toolProblem(form({ secret: '' }), { hasSavedSecret: true })).toBe(
        ''
      );
      expect(toolProblem(form({ secret: '', auth_type: 'none' }))).toBe('');
    });
  });

  describe('a server MCP', () => {
    const getOrder = {
      name: 'get_order',
      title: 'Pedido',
      description: 'Busca o pedido.',
      input_schema: {
        type: 'object',
        properties: { order_id: { type: 'string', description: 'Número' } },
        required: ['order_id'],
      },
      read_only: true,
      too_large: false,
    };
    const server = (overrides = {}) => ({
      ...emptyTool('mcp'),
      name: ' Pedidos ',
      description: ' Servidor de pedidos. ',
      url: ' https://mcp.example.com/mcp ',
      secret: ' segredo-ficticio ',
      mcp_tools: [getOrder],
      ...overrides,
    });

    it('sends the server, its auth and only the saved fields of each tool', () => {
      expect(buildTool(server())).toEqual({
        kind: 'mcp',
        name: 'Pedidos',
        description: 'Servidor de pedidos.',
        url: 'https://mcp.example.com/mcp',
        auth_type: 'bearer',
        auth_header_name: null,
        mcp_tools: [
          {
            name: 'get_order',
            description: 'Busca o pedido.',
            input_schema: getOrder.input_schema,
            read_only: true,
          },
        ],
        secret: 'segredo-ficticio',
      });
    });

    it('opens a saved server with its tools', () => {
      const opened = formFromTool({
        kind: 'mcp',
        name: 'Pedidos',
        url: 'https://mcp.example.com/mcp',
        auth_type: 'none',
        mcp_tools: [getOrder],
      });
      expect(opened.kind).toBe('mcp');
      expect(opened.mcp_tools).toEqual([getOrder]);
      expect(opened.mcp_tools[0]).not.toBe(getOrder);
    });

    it.each([
      [{ url: 'https://mcp.example.com/{{id}}' }, 'MCP_URL'],
      [{ secret: '' }, 'SECRET'],
      [{ mcp_tools: [] }, 'MCP_TOOLS'],
      [{ mcp_tools: Array(16).fill(getOrder) }, 'MCP_TOOLS_MANY'],
    ])('%j is %s', (overrides, problem) => {
      expect(toolProblem(server(overrides))).toBe(problem);
    });

    it('accepts a good server without the HTTP checks', () => {
      expect(toolProblem(server())).toBe('');
    });

    it('lists the parameters of a tool', () => {
      expect(mcpParams(getOrder)).toEqual([
        {
          name: 'order_id',
          type: 'string',
          description: 'Número',
          required: true,
        },
      ]);
      expect(mcpParams({})).toEqual([]);
    });
  });

  it('sends only the filled example values', () => {
    const parameters = [
      { name: 'pedido_id' },
      { name: 'cpf' },
      { name: 'ativo' },
      { name: ' ' },
    ];
    expect(
      testArguments(parameters, { pedido_id: '42', cpf: '', ativo: false })
    ).toEqual({ pedido_id: '42', ativo: false });
  });

  describe('toolStepText', () => {
    it('names the agent, the mode, the status and the time', () => {
      expect(
        toolStepText(t, {
          agent: 'Luna',
          tool: 'Pedido',
          mode: 'action',
          status: 'ok',
          http_status: 200,
          latency_ms: 120,
        })
      ).toBe(
        'CRM_AI_TOOLS.RUN.STEP_BY {"agent":"Luna","tool":"Pedido","mode":"CRM_AI_TOOLS.MODES.ACTION","status":"CRM_AI_TOOLS.STATUSES.OK"} (HTTP 200 · 120 ms)'
      );
    });

    it('keeps an unknown status as it came and leaves out missing details', () => {
      expect(
        toolStepText(t, { tool: 'Pedido', mode: 'read', status: 'novo' })
      ).toBe(
        'CRM_AI_TOOLS.RUN.STEP {"tool":"Pedido","mode":"CRM_AI_TOOLS.MODES.READ","status":"novo"}'
      );
    });
  });
});
