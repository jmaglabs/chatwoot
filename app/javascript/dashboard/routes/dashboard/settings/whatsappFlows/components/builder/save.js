import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import { assignIdentifiers, generateFlowJsonText } from './generator';

// Gives names to new fields, turns the editor model into Flow JSON and sends
// it to the draft on Meta. Returns the updated flow (with Meta's validation
// errors, if any).
export const saveFlowModel = async (inboxId, flowId, model) => {
  assignIdentifiers(model);
  const { data } = await WhatsappFlowsAPI.uploadJson(
    inboxId,
    flowId,
    generateFlowJsonText(model)
  );
  return data;
};
