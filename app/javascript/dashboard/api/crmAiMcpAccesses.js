import ApiClient from './ApiClient';

// Accesses that let an external AI configure the AI agents of the account
// through MCP. Administrators only. The key comes once, in the answer of create;
// delete revokes the access.
class CrmAiMcpAccessesAPI extends ApiClient {
  constructor() {
    super('crm/ai_mcp_accesses', { accountScoped: true });
  }
}

export default new CrmAiMcpAccessesAPI();
