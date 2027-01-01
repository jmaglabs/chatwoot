// Tools of other systems (CrmAiTool): the form of Agente de IA > Ferramentas.
// kind "http": one API address; kind "mcp": a remote MCP server, with the tools of
// the server the administrator allowed (mcp_tools).
import { schemaParams } from 'dashboard/components-next/captain/pageComponents/mcpServer/mcpTools';
import {
  providerName,
  webSearchErrorLabel,
} from 'dashboard/routes/dashboard/settings/crmAi/helpers';

// The same limits of the server.
export const TOOL_LIMITS = {
  NAME: 80,
  DESCRIPTION: 1000,
  URL: 2048,
  PARAMETERS: 10,
  PARAMETER_DESCRIPTION: 300,
  BODY_TEMPLATE: 4000,
  SECRET: 2000,
  HEADER_NAME: 80,
  MCP_TOOLS: 15,
};

export const KINDS = ['http', 'mcp'];

export const METHODS = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'];
export const BODY_METHODS = ['POST', 'PUT', 'PATCH'];
export const AUTH_TYPES = ['none', 'bearer', 'header'];
export const PARAMETER_TYPES = ['string', 'number', 'integer', 'boolean'];
export const TOOL_MODES = ['read', 'action'];
// What the agent may call in one answer (CrmAiAgentTools::MAX_TOOLS).
export const MAX_AGENT_TOOLS = 10;

const PARAMETER_NAME = /^[a-z][a-z0-9_]{0,39}$/;
const PLACEHOLDER = /\{\{\s*([a-z][a-z0-9_]{0,39})\s*\}\}/g;

let lastKey = 0;
const newKey = () => {
  lastKey += 1;
  return lastKey;
};

// key: of the row on the screen.
export const emptyParameter = () => ({
  key: newKey(),
  name: '',
  type: 'string',
  required: false,
  description: '',
});

export const emptyTool = (kind = 'http') => ({
  kind,
  name: '',
  description: '',
  http_method: 'GET',
  url: '',
  auth_type: 'bearer',
  auth_header_name: '',
  secret: '',
  parameters: [],
  body_template: '',
  mcp_tools: [],
});

// The secret never comes back: the field starts blank and blank keeps it.
export const formFromTool = tool => ({
  ...emptyTool(tool.kind || 'http'),
  name: tool.name || '',
  description: tool.description || '',
  http_method: tool.http_method || 'GET',
  url: tool.url || '',
  auth_type: tool.auth_type || 'none',
  auth_header_name: tool.auth_header_name || '',
  parameters: (tool.parameters || []).map(item => ({
    ...emptyParameter(),
    name: item.name,
    type: item.type || 'string',
    required: Boolean(item.required),
    description: item.description || '',
  })),
  body_template: tool.body_template || '',
  mcp_tools: (tool.mcp_tools || []).map(item => ({ ...item })),
});

export const hasBody = method => BODY_METHODS.includes(method);

// A tool of a server MCP as it is saved: what the server said when it was chosen.
export const mcpEntry = item => ({
  name: item.name,
  description: item.description || '',
  input_schema: item.input_schema || {},
  read_only: Boolean(item.read_only),
});

// The parameters of a tool of a server MCP, for the screen.
export const mcpParams = item => schemaParams(item?.input_schema);

const authOf = form => ({
  auth_type: form.auth_type,
  auth_header_name:
    form.auth_type === 'header' ? form.auth_header_name.trim() : null,
});

const withSecret = (form, tool) => {
  const secret = form.auth_type === 'none' ? '' : form.secret.trim();
  return secret ? { ...tool, secret } : tool;
};

// What is sent to the server. The secret only when it was typed.
export const buildTool = form => {
  if (form.kind === 'mcp') {
    return withSecret(form, {
      kind: 'mcp',
      name: form.name.trim(),
      description: form.description.trim(),
      url: form.url.trim(),
      ...authOf(form),
      mcp_tools: form.mcp_tools.map(mcpEntry),
    });
  }
  const tool = {
    kind: 'http',
    name: form.name.trim(),
    description: form.description.trim(),
    http_method: form.http_method,
    url: form.url.trim(),
    ...authOf(form),
    parameters: form.parameters
      .filter(item => item.name.trim())
      .map(item => ({
        name: item.name.trim(),
        type: item.type,
        required: Boolean(item.required),
        description: item.description.trim(),
      })),
    body_template: hasBody(form.http_method) ? form.body_template.trim() : '',
  };
  return withSecret(form, tool);
};

// Names used by {{name}} in a text.
export const placeholdersIn = text =>
  [...(text || '').matchAll(PLACEHOLDER)].map(match => match[1]);

export const isParameterNameValid = name => PARAMETER_NAME.test(name.trim());

const isJson = text => {
  try {
    JSON.parse(text);
    return true;
  } catch (error) {
    return false;
  }
};

const authProblem = (form, hasSavedSecret) => {
  if (form.auth_type === 'header' && !form.auth_header_name.trim()) {
    return 'HEADER';
  }
  if (form.auth_type !== 'none' && !form.secret.trim() && !hasSavedSecret) {
    return 'SECRET';
  }
  return '';
};

const mcpProblem = (form, hasSavedSecret) => {
  if (form.url.includes('{{')) return 'MCP_URL';
  const auth = authProblem(form, hasSavedSecret);
  if (auth) return auth;
  if (!form.mcp_tools.length) return 'MCP_TOOLS';
  if (form.mcp_tools.length > TOOL_LIMITS.MCP_TOOLS) return 'MCP_TOOLS_MANY';
  return '';
};

// Key of CRM_AI_TOOLS.FORM.ERRORS for the first problem the screen can see,
// or ''. The server checks everything again (and the address in more depth).
export const toolProblem = (form, { hasSavedSecret = false } = {}) => {
  if (!form.name.trim()) return 'NAME';
  if (!form.description.trim()) return 'DESCRIPTION';
  if (!/^https?:\/\/\S+$/i.test(form.url.trim())) return 'URL';
  if (form.kind === 'mcp') return mcpProblem(form, hasSavedSecret);
  if (form.parameters.some(item => !isParameterNameValid(item.name))) {
    return 'PARAMETER_NAME';
  }
  const names = form.parameters.map(item => item.name.trim());
  if (new Set(names).size !== names.length) return 'PARAMETER_TAKEN';
  const body = hasBody(form.http_method) ? form.body_template.trim() : '';
  if (body && !isJson(body)) return 'BODY';
  const used = [...placeholdersIn(form.url), ...placeholdersIn(body)];
  if (used.some(name => !names.includes(name))) return 'PLACEHOLDER';
  return authProblem(form, hasSavedSecret);
};

// Example values of the test: one per parameter, kept when the list changes.
export const testArguments = (parameters, values) =>
  Object.fromEntries(
    parameters
      .filter(item => item.name.trim() && `${values[item.name] ?? ''}` !== '')
      .map(item => [item.name.trim(), values[item.name]])
  );

// Statuses of a call (Crm::AiTools::Toolbox and Tester), keys of CRM_AI_TOOLS.STATUSES.
export const TOOL_STATUSES = [
  'ok',
  'client_error',
  'missing_arguments',
  'unsafe_url',
  'timeout',
  'connection',
  'too_large',
  'not_text',
  'redirect',
  'unauthorized',
  'rate_limited',
  'server_error',
  'protocol',
  'internal',
  'limit',
  'simulated',
  'confirmation_asked',
  'approval_asked',
];

export const toolStatusText = (t, status) =>
  TOOL_STATUSES.includes(status)
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`CRM_AI_TOOLS.STATUSES.${status.toUpperCase()}`)
    : status;

// One call of a tool in "Execuções da IA" and in the test of the agent: its
// name, how it may be used, the status and the time; never the data.
// A web search or a page read: the service, the short query (already masked
// by the server) or the site, the result and the time.
const webStepText = (t, step) => {
  const values = {
    agent: step.agent,
    provider: providerName(step.provider),
    query: step.query || '',
  };
  if (step.status === 'limit') return t('CRM_AI_TOOLS.RUN.WEB_LIMIT');
  const kind = step.tool === 'read_web_page' ? 'WEB_READ' : 'WEB_SEARCH';
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  let text = t(`CRM_AI_TOOLS.RUN.${kind}${step.agent ? '_BY' : ''}`, values);
  if (step.status !== 'ok') {
    text = t('CRM_AI_TOOLS.RUN.WEB_FAILED', {
      text,
      reason: webSearchErrorLabel(t, step.error_code),
    });
  }
  return Number.isFinite(step.latency_ms)
    ? `${text} (${step.latency_ms} ms)`
    : text;
};

// An image or a video the agent created (Crm::AiAgents::MediaCreation): the
// model, the result and the time; never the prompt or the file.
const MEDIA_ERRORS = {
  media_no_credits: 'NO_CREDITS',
  media_unauthorized: 'UNAUTHORIZED',
  over_budget: 'BUDGET',
  video_model_unavailable: 'MODEL',
};
const mediaStepText = (t, step) => {
  const video = step.tool === 'create_video';
  if (step.status === 'limit') return t('CRM_AI_TOOLS.RUN.MEDIA_LIMIT');
  if (step.status === 'simulated') {
    return video
      ? t('CRM_AI_TOOLS.RUN.VIDEO_SIMULATED')
      : t('CRM_AI_TOOLS.RUN.IMAGE_SIMULATED');
  }
  let text;
  if (step.status === 'ok') {
    const values = { agent: step.agent, model: step.model || '' };
    const kind = video ? 'VIDEO' : 'IMAGE';
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    text = t(`CRM_AI_TOOLS.RUN.${kind}${step.agent ? '_BY' : ''}`, values);
  } else {
    const code = MEDIA_ERRORS[step.error_code] || 'OTHER';
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    const reason = t(`CRM_AI_TOOLS.RUN.MEDIA_ERRORS.${code}`);
    text = video
      ? t('CRM_AI_TOOLS.RUN.VIDEO_FAILED', { reason })
      : t('CRM_AI_TOOLS.RUN.IMAGE_FAILED', { reason });
  }
  return Number.isFinite(step.latency_ms)
    ? `${text} (${step.latency_ms} ms)`
    : text;
};

export const toolStepText = (t, step) => {
  if (step.web) return webStepText(t, step);
  if (step.media) return mediaStepText(t, step);
  const values = {
    agent: step.agent,
    tool: step.tool,
    mode:
      step.mode === 'action'
        ? t('CRM_AI_TOOLS.MODES.ACTION')
        : t('CRM_AI_TOOLS.MODES.READ'),
    status: toolStatusText(t, step.status),
  };
  const text = step.agent
    ? t('CRM_AI_TOOLS.RUN.STEP_BY', values)
    : t('CRM_AI_TOOLS.RUN.STEP', values);
  const details = [
    step.http_status ? `HTTP ${step.http_status}` : '',
    Number.isFinite(step.latency_ms) ? `${step.latency_ms} ms` : '',
  ].filter(Boolean);
  return details.length ? `${text} (${details.join(' · ')})` : text;
};
