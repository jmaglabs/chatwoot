import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  createBlock,
  duplicateBlock,
  emptyFlow,
  insertBlock,
  moveBlock,
  normalizeFlow,
  problemsByBlock,
  removeBlock,
  replaceBlock,
  setExit,
} from '../helpers/flow';
import {
  START_NODE,
  arrangeFlow,
  ensurePositions,
  freeSpot,
  roundPosition,
} from '../helpers/layout';
import { CONTACT_FIELDS } from '../helpers/constants';

// State of the flow on the editor: blocks, the selected one, problems and the
// lists the forms pick from (labels, teams...). Shared with the block forms
// through provide/inject. Nothing is saved until "Save".
export const useChatbotEditor = () => {
  const { t } = useI18n();
  const flow = ref(emptyFlow());
  const selectedId = ref(null);
  const problems = ref([]);
  const lookups = {
    labels: ref([]),
    teams: ref([]),
    agents: ref([]),
    funnels: ref([]),
    // Off when the account has no Funnels module: no "move in funnel".
    funnelsOn: ref(false),
    followups: ref([]),
    // Off when the account has no Follow-ups module: no "start follow-up".
    followupsOn: ref(false),
    attributes: ref([]),
    chatbots: ref([]),
  };

  const load = data => {
    // Old chatbots get their places here, before the screen keeps a copy to
    // compare: a layout alone is not a change to save.
    flow.value = ensurePositions(normalizeFlow(data));
    selectedId.value = null;
  };

  const blocks = computed(() => flow.value.blocks);
  const selectedBlock = computed(
    () => blocks.value.find(block => block.id === selectedId.value) || null
  );
  const errors = computed(() => problemsByBlock(problems.value));

  const position = id => blocks.value.findIndex(block => block.id === id) + 1;

  // "3. Question", as on the cards.
  const blockName = id => {
    const block = blocks.value.find(item => item.id === id);
    if (!block) return '';
    return `${position(id)}. ${t(`CRM_CHATBOTS.BLOCKS.${block.type}`)}`;
  };

  // `place` is where it shows on the canvas; without one it goes right of
  // `afterId` or under the other blocks.
  const add = (type, afterId = null, place = null) => {
    const after = blocks.value.find(item => item.id === afterId) || null;
    const block = {
      ...createBlock(blocks.value, type),
      position: place ? roundPosition(place) : freeSpot(blocks.value, after),
    };
    flow.value = insertBlock(flow.value, block, afterId);
    selectedId.value = block.id;
    return block;
  };

  const update = (id, changes) => {
    const block = blocks.value.find(item => item.id === id);
    if (block) flow.value = replaceBlock(flow.value, { ...block, ...changes });
  };

  const replace = block => {
    flow.value = replaceBlock(flow.value, block);
  };

  const remove = id => {
    flow.value = removeBlock(flow.value, id);
    if (selectedId.value === id) selectedId.value = null;
  };

  const duplicate = id => {
    flow.value = duplicateBlock(flow.value, id);
  };

  const move = (id, offset) => {
    flow.value = moveBlock(flow.value, id, offset);
  };

  const setStart = id => {
    flow.value = { ...flow.value, start: id };
  };

  // A line on the canvas: from an exit of a block (or from the start) to
  // another block. An empty target removes the line.
  const connect = (fromId, key, target) => {
    if (fromId === target) return;
    if (fromId === START_NODE) {
      setStart(target || null);
      return;
    }
    const block = blocks.value.find(item => item.id === fromId);
    if (!block) return;
    if (target && !blocks.value.some(item => item.id === target)) return;
    flow.value = replaceBlock(flow.value, setExit(block, key, target || ''));
  };

  const setPosition = (id, place) =>
    update(id, { position: roundPosition(place) });

  const arrange = () => {
    flow.value = arrangeFlow(flow.value);
  };

  const setTriggers = triggers => {
    flow.value = { ...flow.value, triggers };
  };

  // Blocks an exit can lead to ("" passes to the AI or the team).
  const exitOptions = (fromId, emptyLabel) => [
    { value: '', label: emptyLabel },
    ...blocks.value
      .filter(block => block.id !== fromId)
      .map(block => ({ value: block.id, label: blockName(block.id) })),
  ];

  const fieldOptions = computed(() => [
    ...CONTACT_FIELDS.map(field => ({
      value: field,
      label: t(`CRM_CHATBOTS.CONTACT_FIELDS.${field.replace('.', '_')}`),
    })),
    ...lookups.attributes.value
      .filter(attribute =>
        ['contact_attribute', 'conversation_attribute'].includes(
          attribute.attribute_model
        )
      )
      .map(attribute => {
        const model =
          attribute.attribute_model === 'contact_attribute'
            ? 'contact'
            : 'conversation';
        return {
          value: `${model}.custom.${attribute.attribute_key}`,
          label: t(`CRM_CHATBOTS.FIELD_OF.${model}`, {
            name: attribute.attribute_display_name,
          }),
        };
      }),
  ]);

  return {
    flow,
    blocks,
    selectedId,
    selectedBlock,
    problems,
    errors,
    lookups,
    fieldOptions,
    load,
    position,
    blockName,
    add,
    update,
    replace,
    remove,
    duplicate,
    move,
    setStart,
    setTriggers,
    connect,
    setPosition,
    arrange,
    exitOptions,
  };
};
