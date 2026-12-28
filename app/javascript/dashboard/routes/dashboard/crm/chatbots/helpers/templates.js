// Ready-made flows for a new chatbot. They use only what every account has
// (contact fields, business hours and the follow of Instagram), so they are valid as they come; the
// texts are in the language of the screen and can be changed in the editor.
// An exit without a block passes to the AI agents of the inbox or the team.

export const TEMPLATE_IDS = [
  'welcome',
  'collect',
  'after_hours',
  'instagram_follow',
];

const key = (id, name) => `CRM_CHATBOTS.TEMPLATES.${id}.${name}`;

const BUILDERS = {
  welcome: text => ({
    triggers: [{ type: 'first_contact' }],
    start: 'message_1',
    blocks: [
      { id: 'message_1', type: 'message', text: text('HELLO'), next: 'menu_2' },
      {
        id: 'menu_2',
        type: 'menu',
        text: text('MENU'),
        options: [
          { title: text('OPTION_BUY') },
          { title: text('OPTION_SUPPORT'), next: 'team_3' },
          { title: text('OPTION_PERSON'), next: 'team_3' },
        ],
        failed_next: 'team_3',
      },
      { id: 'team_3', type: 'team', text: text('TEAM') },
    ],
  }),
  collect: text => ({
    triggers: [{ type: 'first_contact' }],
    start: 'message_1',
    blocks: [
      {
        id: 'message_1',
        type: 'message',
        text: text('HELLO'),
        next: 'question_2',
      },
      {
        id: 'question_2',
        type: 'question',
        text: text('NAME'),
        answer_type: 'text',
        save_to: 'contact.name',
        next: 'question_3',
      },
      {
        id: 'question_3',
        type: 'question',
        text: text('EMAIL'),
        answer_type: 'email',
        save_to: 'contact.email',
        next: 'team_4',
      },
      { id: 'team_4', type: 'team', text: text('TEAM') },
    ],
  }),
  after_hours: text => ({
    triggers: [{ type: 'any_message' }],
    start: 'condition_1',
    blocks: [
      {
        id: 'condition_1',
        type: 'condition',
        match: 'all',
        rules: [{ type: 'business_hours', operator: 'closed' }],
        next: 'team_2',
      },
      { id: 'team_2', type: 'team', text: text('CLOSED') },
    ],
  }),
  instagram_follow: text => ({
    triggers: [
      { type: 'keyword', match: 'contains', keywords: [text('KEYWORD')] },
      { type: 'story_reply' },
    ],
    start: 'condition_1',
    blocks: [
      {
        id: 'condition_1',
        type: 'condition',
        match: 'all',
        rules: [{ type: 'instagram_follow', operator: 'follows' }],
        next: 'message_3',
        else_next: 'menu_2',
      },
      {
        id: 'menu_2',
        type: 'menu',
        text: text('ASK'),
        options: [{ title: text('OPTION_DONE'), next: 'condition_1' }],
      },
      { id: 'message_3', type: 'message', text: text('CONTENT') },
    ],
  }),
};

// The first name of the customer, filled in when the message goes out.
const FIRST_NAME = '{{contact.first_name}}';

// The flow of a template, with its texts translated by `t`.
export const templateFlow = (id, t) =>
  BUILDERS[id]?.(name => t(key(id, name), { name: FIRST_NAME })) || null;

export const templateName = (id, t) => t(key(id, 'TITLE'));
export const templateDescription = (id, t) => t(key(id, 'DESCRIPTION'));
