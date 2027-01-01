// Catálogo de integrações: well-known services an administrator connects in a
// few steps. Each entry only fills the form of a tool (CrmAiTool); the account
// brings its own key and nothing is called until it is saved and an agent uses it.
// Only services that accept a fixed key (no sign-in screen) and charge nothing
// beyond the plan the account already has with them.
import { emptyParameter, emptyTool } from './tools';

export const CATEGORIES = [
  'crm',
  'payments',
  'projects',
  'messages',
  'data',
  'public',
];

// Parts of an address or body that only the account knows. They must be changed
// before saving.
export const MARKERS = ['YOUR-COMPANY', 'YOUR-SENDER', 'BASE-ID', 'TABLE-NAME'];

const http = (url, extra = {}) => ({
  kind: 'http',
  method: 'GET',
  url,
  auth: 'bearer',
  header: '',
  params: [],
  body: '',
  ...extra,
});
const mcp = url => ({ ...http(url), kind: 'mcp' });
const post = (url, body, params) => http(url, { method: 'POST', body, params });

export const SERVICES = [
  {
    key: 'hubspot',
    name: 'HubSpot',
    category: 'crm',
    hosts: ['api.hubapi.com', 'mcp.hubspot.com'],
    ...http(
      'https://api.hubapi.com/crm/v3/objects/contacts/{{email}}?idProperty=email',
      { params: ['email'] }
    ),
  },
  {
    key: 'pipedrive',
    name: 'Pipedrive',
    category: 'crm',
    hosts: ['pipedrive.com'],
    ...http('https://YOUR-COMPANY.pipedrive.com/api/v2/persons/search', {
      auth: 'header',
      header: 'x-api-token',
      params: ['term'],
    }),
  },
  {
    key: 'stripe',
    name: 'Stripe',
    category: 'payments',
    hosts: ['mcp.stripe.com', 'api.stripe.com'],
    ...mcp('https://mcp.stripe.com'),
  },
  {
    key: 'asaas',
    name: 'Asaas',
    category: 'payments',
    hosts: ['api.asaas.com', 'api-sandbox.asaas.com'],
    ...http('https://api.asaas.com/v3/customers?cpfCnpj={{cpf_cnpj}}', {
      auth: 'header',
      header: 'access_token',
      params: ['cpf_cnpj'],
    }),
  },
  {
    key: 'github',
    name: 'GitHub',
    category: 'projects',
    hosts: ['api.githubcopilot.com', 'api.github.com'],
    ...mcp('https://api.githubcopilot.com/mcp/'),
  },
  {
    key: 'linear',
    name: 'Linear',
    category: 'projects',
    hosts: ['mcp.linear.app', 'api.linear.app'],
    ...mcp('https://mcp.linear.app/mcp'),
  },
  {
    key: 'asana',
    name: 'Asana',
    category: 'projects',
    hosts: ['app.asana.com', 'mcp.asana.com'],
    ...http('https://app.asana.com/api/1.0/projects/{{project_id}}/tasks', {
      params: ['project_id'],
    }),
  },
  {
    key: 'clickup',
    name: 'ClickUp',
    category: 'projects',
    hosts: ['api.clickup.com', 'mcp.clickup.com'],
    // The personal token goes as it is, without "Bearer".
    ...http('https://api.clickup.com/api/v2/task/{{task_id}}', {
      auth: 'header',
      header: 'Authorization',
      params: ['task_id'],
    }),
  },
  {
    key: 'slack',
    name: 'Slack',
    category: 'messages',
    sends: true,
    hosts: ['slack.com', 'mcp.slack.com'],
    ...post(
      'https://slack.com/api/chat.postMessage',
      '{"channel": "{{channel}}", "text": "{{message}}"}',
      ['channel', 'message']
    ),
  },
  {
    key: 'resend',
    name: 'Resend',
    category: 'messages',
    sends: true,
    hosts: ['api.resend.com'],
    ...post(
      'https://api.resend.com/emails',
      '{"from": "YOUR-SENDER", "to": "{{to}}", "subject": "{{subject}}", "text": "{{message}}"}',
      ['to', 'subject', 'message']
    ),
  },
  {
    key: 'brevo',
    name: 'Brevo',
    category: 'messages',
    hosts: ['api.brevo.com'],
    ...http('https://api.brevo.com/v3/contacts/{{email}}', {
      auth: 'header',
      header: 'api-key',
      params: ['email'],
    }),
  },
  {
    key: 'airtable',
    name: 'Airtable',
    category: 'data',
    hosts: ['api.airtable.com', 'mcp.airtable.com'],
    ...http('https://api.airtable.com/v0/BASE-ID/TABLE-NAME'),
  },
  {
    key: 'viacep',
    name: 'ViaCEP',
    category: 'public',
    hosts: ['viacep.com.br'],
    ...http('https://viacep.com.br/ws/{{cep}}/json/', {
      auth: 'none',
      params: ['cep'],
    }),
  },
  {
    key: 'frankfurter',
    name: 'Frankfurter',
    category: 'public',
    hosts: ['api.frankfurter.dev', 'api.frankfurter.app'],
    ...http(
      'https://api.frankfurter.dev/v2/rates?base={{base}}&quotes={{quotes}}',
      {
        auth: 'none',
        params: ['base', 'quotes'],
      }
    ),
  },
];

export const findService = key =>
  SERVICES.find(service => service.key === key) || null;

const textKey = (service, field) =>
  `CRM_AI_CATALOG.SERVICES.${service.key.toUpperCase()}.${field}`;

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
export const serviceText = (t, service, field) => t(textKey(service, field));

// The form of "Nova ferramenta" already filled for one service.
export const formForService = (t, service) => ({
  ...emptyTool(service.kind),
  name: serviceText(t, service, 'TOOL_NAME'),
  description: serviceText(t, service, 'TOOL_DESCRIPTION'),
  http_method: service.method,
  url: service.url,
  auth_type: service.auth,
  auth_header_name: service.header,
  parameters: service.params.map(name => ({
    ...emptyParameter(),
    name,
    required: true,
    description: t(`CRM_AI_CATALOG.PARAMS.${name.toUpperCase()}`),
  })),
  body_template: service.body,
});
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */

// The first part still to be changed, or ''.
export const pendingMarker = form =>
  MARKERS.find(marker =>
    `${form.url} ${form.body_template}`.includes(marker)
  ) || '';

const hostOf = url => {
  try {
    return new URL(url).hostname.toLowerCase();
  } catch (error) {
    return '';
  }
};

export const serviceOfTool = tool => {
  const host = hostOf(tool.url);
  if (!host) return null;
  return (
    SERVICES.find(service =>
      service.hosts.some(
        domain => host === domain || host.endsWith(`.${domain}`)
      )
    ) || null
  );
};

// What the account already connected: { [service.key]: { tools, agents } },
// with each agent once. A turned off tool does not count.
export const connectionsOf = tools =>
  tools
    .filter(tool => tool.enabled)
    .reduce((found, tool) => {
      const service = serviceOfTool(tool);
      if (!service) return found;
      const entry = found[service.key] || { tools: [], agents: [] };
      const known = new Set(entry.agents.map(agent => agent.id));
      const agents = (tool.agents || []).filter(agent => !known.has(agent.id));
      return {
        ...found,
        [service.key]: {
          tools: [...entry.tools, tool],
          agents: [...entry.agents, ...agents],
        },
      };
    }, {});
