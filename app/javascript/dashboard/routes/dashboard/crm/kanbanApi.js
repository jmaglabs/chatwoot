import AttributesAPI from 'dashboard/api/attributes';
import ConversationAPI from 'dashboard/api/inbox/conversation';

const STAGE_KEY = 'jmag_crm_stage';
const ATTRIBUTE_MODEL = 'conversation_attribute';

export const DEFAULT_STAGE_KEYS = ['NEW', 'IN_PROGRESS', 'PROPOSAL', 'WON'];

export async function getStageDefinition() {
  const { data } = await AttributesAPI.getAttributesByModel();
  return data.find(
    attribute =>
      attribute.attribute_model === ATTRIBUTE_MODEL &&
      attribute.attribute_key === STAGE_KEY
  );
}

export async function createStageDefinition({ name, description, stages }) {
  const { data } = await AttributesAPI.create({
    attribute_display_name: name,
    attribute_description: description,
    attribute_display_type: 'list',
    attribute_key: STAGE_KEY,
    attribute_model: ATTRIBUTE_MODEL,
    attribute_values: stages,
  });
  return data;
}

export function stageOptions(definition) {
  if (definition?.attribute_display_type !== 'list') return [];

  const labels = new Map();
  (definition.attribute_values || []).forEach(label => {
    const key = label.toLowerCase();
    if (key.trim() && !labels.has(key)) labels.set(key, label);
  });
  return [...labels.values()];
}

export async function getStageConversations(stage, page, options) {
  const { data } = await ConversationAPI.filter(
    {
      page,
      queryData: {
        payload: [
          {
            attribute_key: STAGE_KEY,
            custom_attribute_type: ATTRIBUTE_MODEL,
            filter_operator: stage === null ? 'is_not_present' : 'equal_to',
            values: stage === null ? [] : [stage],
            query_operator: null,
          },
        ],
      },
    },
    options
  );
  return { conversations: data.payload, count: data.meta.all_count };
}

export function moveConversation(conversationId, stage) {
  return ConversationAPI.updateCustomAttributes({
    conversationId,
    customAttributes: { [STAGE_KEY]: stage },
    merge: true,
  });
}
