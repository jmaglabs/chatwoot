import { useI18n } from 'vue-i18n';

// The short texts of a block on the list and on the canvas: a one-line
// summary, the name of each exit and where it goes.
export const useBlockText = editor => {
  const { t } = useI18n();

  const nameOf = (list, id) =>
    list.find(item => String(item.id) === String(id))?.name || '';

  const summary = block => {
    switch (block.type) {
      case 'menu':
        return [block.text, (block.options || []).map(o => o.title).join(' · ')]
          .filter(Boolean)
          .join(' — ');
      case 'message':
        return [block.media?.name, block.text].filter(Boolean).join(' · ');
      case 'question':
        return block.text;
      case 'condition':
        return t(
          'CRM_CHATBOTS.SUMMARY.RULES',
          { count: (block.rules || []).length },
          (block.rules || []).length
        );
      case 'action':
        return (block.actions || [])
          .map(action => t(`CRM_CHATBOTS.ACTION_TYPES.${action.type}`))
          .join(' · ');
      case 'wait':
        return t(
          `CRM_CHATBOTS.SUMMARY.WAIT.${block.unit || 'hours'}`,
          { count: block.amount || 0 },
          block.amount || 0
        );
      case 'chatbot':
        return nameOf(editor.lookups.chatbots.value, block.chatbot_id);
      case 'team':
        return [
          nameOf(editor.lookups.teams.value, block.team_id),
          nameOf(editor.lookups.agents.value, block.user_id),
          block.text,
        ]
          .filter(Boolean)
          .join(' · ');
      default:
        return block.text;
    }
  };

  const exitLabel = (block, key) => {
    if (key.startsWith('option:')) {
      const index = Number(key.split(':')[1]);
      const title = block.options?.[index]?.title;
      return title || t('CRM_CHATBOTS.EXITS.OPTION', { number: index + 1 });
    }
    if (block.type === 'condition' && key === 'next') {
      return t('CRM_CHATBOTS.EXITS.yes');
    }
    return t(`CRM_CHATBOTS.EXITS.${key}`);
  };

  // An exit without a block passes to the AI or the team; a time to answer
  // without one ends the chatbot.
  const emptyLabel = key =>
    t(
      key === 'timeout_next'
        ? 'CRM_CHATBOTS.EXITS.EMPTY_TIMEOUT'
        : 'CRM_CHATBOTS.EXITS.EMPTY'
    );

  const targetLabel = exit =>
    exit.target ? editor.blockName(exit.target) : emptyLabel(exit.key);

  return { summary, exitLabel, emptyLabel, targetLabel };
};
