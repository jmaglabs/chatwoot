export const ROUTES = {
  INDEX: 'crm_chatbots',
  EDITOR: 'crm_chatbot',
};

export const CHATBOT_ROUTE_NAMES = Object.values(ROUTES);

// Same lists as Crm::Chatbots::Flow and Crm::Chatbots::Rules.
export const TRIGGER_TYPES = [
  'keyword',
  'story_reply',
  'story_mention',
  'first_contact',
  'any_message',
];
export const KEYWORD_MATCHES = ['contains', 'exact', 'starts_with'];

export const BLOCK_TYPES = [
  'message',
  'menu',
  'question',
  'condition',
  'action',
  'wait',
  'chatbot',
  'ai',
  'team',
  'end',
];

export const BLOCK_ICONS = {
  message: 'i-lucide-message-square',
  menu: 'i-lucide-list',
  question: 'i-lucide-circle-help',
  condition: 'i-lucide-git-branch',
  action: 'i-lucide-zap',
  wait: 'i-lucide-hourglass',
  chatbot: 'i-lucide-bot',
  ai: 'i-lucide-sparkles',
  team: 'i-lucide-users',
  end: 'i-lucide-flag',
};

// Exits of each block, besides the menu options (Crm::Chatbots::Flow::EXITS).
export const BLOCK_EXITS = {
  message: ['next'],
  menu: ['failed_next', 'timeout_next'],
  question: ['next', 'failed_next', 'timeout_next'],
  condition: ['next', 'else_next'],
  action: ['next'],
  wait: ['next', 'reply_next'],
};

export const ANSWER_TYPES = ['text', 'number', 'email', 'phone', 'cpf', 'date'];
export const ACTION_TYPES = [
  'add_label',
  'remove_label',
  'set_field',
  'move_stage',
  'set_team',
  'start_followup',
];
// Actions of a module the account may not have (AccountModules).
export const ACTION_MODULES = {
  move_stage: 'funnelsOn',
  start_followup: 'followupsOn',
};
export const RULE_TYPES = [
  'label',
  'field',
  'business_hours',
  'instagram_follow',
];
export const RULE_OPERATORS = {
  label: ['has', 'has_not'],
  field: [
    'filled',
    'empty',
    'equals',
    'not_equals',
    'contains',
    'greater',
    'less',
  ],
  business_hours: ['open', 'closed'],
  instagram_follow: ['follows', 'not_follows'],
};
export const OPERATORS_WITHOUT_VALUE = ['filled', 'empty'];
export const WAIT_UNITS = ['seconds', 'minutes', 'hours', 'days'];
export const WAIT_UNIT_SECONDS = {
  seconds: 1,
  minutes: 60,
  hours: 3600,
  days: 86400,
};

export const CONTACT_FIELDS = [
  'contact.name',
  'contact.email',
  'contact.phone_number',
];
// What each contact field keeps (Crm::Chatbots::Fields::CONTACT_ANSWERS).
export const CONTACT_FIELD_ANSWERS = {
  'contact.name': ['text'],
  'contact.email': ['email'],
  'contact.phone_number': ['phone'],
};
// What each type of custom attribute keeps (Crm::Chatbots::Fields::ANSWERS).
export const ATTRIBUTE_ANSWERS = {
  text: ANSWER_TYPES,
  link: ['text'],
  number: ['number'],
  currency: ['number'],
  percent: ['number'],
  date: ['date'],
  list: ['text'],
  checkbox: [],
};

export const MESSAGE_VARIABLES = [
  'contact.first_name',
  'contact.name',
  'contact.email',
  'contact.phone_number',
  'agent.name',
  'inbox.name',
];

// Same limits as the backend (CrmChatbot, Validator, BlockValidation).
export const LIMITS = {
  NAME_MAX: 80,
  DESCRIPTION_MAX: 300,
  MAX_BLOCKS: 200,
  MAX_TRIGGERS: 10,
  KEYWORDS_MAX: 50,
  KEYWORD_MAX: 60,
  OPTIONS_MAX: 10,
  OPTION_MAX: 24,
  TEXT_MAX: 4000,
  ERROR_TEXT_MAX: 1000,
  VALUE_MAX: 1000,
  ATTEMPTS_MAX: 10,
  RULES_MAX: 10,
  ACTIONS_MAX: 10,
  TIMEOUT_MINUTES_MAX: 30 * 24 * 60,
  WAIT_SECONDS_MAX: 30 * 24 * 3600,
  TEST_TEXT_MAX: 1000,
};

// What a message can carry: the same kinds of file the server accepts
// (Crm::Chatbots::Media), the limits of WhatsApp.
export const MEDIA_ACCEPT = [
  'image/jpeg',
  'image/png',
  'video/mp4',
  'audio/aac',
  'audio/mp4',
  'audio/mpeg',
  'audio/amr',
  'audio/ogg',
  '.pdf',
  '.txt',
  '.csv',
  '.doc',
  '.docx',
  '.xls',
  '.xlsx',
  '.ppt',
  '.pptx',
].join(',');

export const MEDIA_ICONS = {
  image: 'i-lucide-image',
  video: 'i-lucide-video',
  audio: 'i-lucide-music',
  file: 'i-lucide-file-text',
};

export const DEFAULT_ATTEMPTS = 3;
export const DEFAULT_TIMEOUT_MINUTES = 23 * 60;
