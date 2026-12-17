import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import { assignIdentifiers, generateFlowJsonText } from './generator';
import { modelMapping } from './mapping';

// Gives names to new fields, turns the editor model into Flow JSON, sends it
// to the draft on Meta and saves where each answer goes on the contact.
// Returns the updated flow (with Meta's validation errors, if any) and
// `mappingSaved` (false when only the contact mapping failed).
export const saveFlowModel = async (inboxId, flowId, model) => {
  assignIdentifiers(model);
  const { data } = await WhatsappFlowsAPI.uploadJson(
    inboxId,
    flowId,
    generateFlowJsonText(model)
  );
  try {
    const { data: mapped } = await WhatsappFlowsAPI.updateContactMapping(
      inboxId,
      flowId,
      modelMapping(model)
    );
    return {
      ...data,
      ...mapped,
      validation_errors: data.validation_errors ?? mapped.validation_errors,
      mappingSaved: true,
    };
  } catch {
    return { ...data, mappingSaved: false };
  }
};
