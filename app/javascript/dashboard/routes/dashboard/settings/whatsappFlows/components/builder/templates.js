import { newBlock, newScreen } from './blocks';

// Ready Flows to start from. Texts come from i18n
// (WHATSAPP_FLOWS.BUILDER.TEMPLATES.<ID>) and respect Meta's limits; each one
// suggests the Meta category of the Flow.

const SAVE_TO = { email: 'email', phone: 'phone' };

const field = (type, label, extra = {}) => {
  const saveTo = extra.saveTo || SAVE_TO[type];
  return {
    ...newBlock(type, { label, options: extra.options }),
    ...(extra.required === false ? { required: false } : {}),
    ...(extra.helper ? { helper: extra.helper } : {}),
    ...(saveTo ? { saveTo } : {}),
  };
};
// The person's own data goes to the contact right away.
const name = label => field('shortText', label, { saveTo: 'name' });
const heading = text => newBlock('heading', { text });
const body = text => newBlock('text', { text });

const BUILDERS = {
  SIGN_UP: (tt, next, submit) => [
    newScreen({
      title: tt('P1_TITLE'),
      footerLabel: next,
      blocks: [
        heading(tt('HEADING')),
        name(tt('NAME_FIELD')),
        field('email', tt('EMAIL')),
        field('phone', tt('PHONE')),
      ],
    }),
    newScreen({
      title: tt('P2_TITLE'),
      footerLabel: submit,
      blocks: [
        field('date', tt('BIRTHDAY'), { required: false }),
        field('optIn', tt('OPT_IN')),
      ],
    }),
  ],
  APPOINTMENT_BOOKING: (tt, next) => [
    newScreen({
      title: tt('P1_TITLE'),
      footerLabel: next,
      blocks: [
        body(tt('INTRO')),
        field('singleChoice', tt('SERVICE'), {
          options: [tt('SERVICE_1'), tt('SERVICE_2'), tt('SERVICE_3')],
        }),
        field('date', tt('DATE')),
        field('singleChoice', tt('PERIOD'), {
          options: [tt('PERIOD_1'), tt('PERIOD_2'), tt('PERIOD_3')],
        }),
      ],
    }),
    newScreen({
      title: tt('P2_TITLE'),
      footerLabel: tt('SUBMIT'),
      blocks: [
        name(tt('NAME_FIELD')),
        field('phone', tt('PHONE')),
        field('longText', tt('NOTES'), { required: false }),
      ],
    }),
  ],
  SURVEY: (tt, next, submit) => [
    newScreen({
      title: tt('P1_TITLE'),
      footerLabel: submit,
      blocks: [
        body(tt('INTRO')),
        field('singleChoice', tt('RATING'), {
          options: [
            tt('RATING_1'),
            tt('RATING_2'),
            tt('RATING_3'),
            tt('RATING_4'),
          ],
        }),
        field('singleChoice', tt('RECOMMEND'), {
          options: [tt('RECOMMEND_1'), tt('RECOMMEND_2'), tt('RECOMMEND_3')],
        }),
        field('longText', tt('COMMENTS'), { required: false }),
      ],
    }),
  ],
  CONTACT_US: (tt, next, submit) => [
    newScreen({
      title: tt('P1_TITLE'),
      footerLabel: submit,
      blocks: [
        name(tt('NAME_FIELD')),
        field('email', tt('EMAIL')),
        field('singleChoice', tt('SUBJECT'), {
          options: [
            tt('SUBJECT_1'),
            tt('SUBJECT_2'),
            tt('SUBJECT_3'),
            tt('SUBJECT_4'),
          ],
        }),
        field('longText', tt('MESSAGE')),
      ],
    }),
  ],
  LEAD_GENERATION: (tt, next, submit) => [
    newScreen({
      title: tt('P1_TITLE'),
      footerLabel: next,
      blocks: [
        heading(tt('HEADING')),
        name(tt('NAME_FIELD')),
        field('phone', tt('PHONE')),
        field('email', tt('EMAIL'), { required: false }),
        field('shortText', tt('COMPANY'), { required: false }),
      ],
    }),
    newScreen({
      title: tt('P2_TITLE'),
      footerLabel: submit,
      blocks: [
        field('multiChoice', tt('INTEREST'), {
          options: [tt('INTEREST_1'), tt('INTEREST_2'), tt('INTEREST_3')],
        }),
        field('singleChoice', tt('WHEN'), {
          options: [tt('WHEN_1'), tt('WHEN_2'), tt('WHEN_3')],
        }),
        field('optIn', tt('OPT_IN')),
      ],
    }),
  ],
};

export const TEMPLATES = [
  { id: 'SIGN_UP', icon: 'i-lucide-user-plus', category: 'SIGN_UP' },
  {
    id: 'APPOINTMENT_BOOKING',
    icon: 'i-lucide-calendar-check',
    category: 'APPOINTMENT_BOOKING',
  },
  { id: 'SURVEY', icon: 'i-lucide-star', category: 'SURVEY' },
  { id: 'CONTACT_US', icon: 'i-lucide-mail', category: 'CONTACT_US' },
  {
    id: 'LEAD_GENERATION',
    icon: 'i-lucide-target',
    category: 'LEAD_GENERATION',
  },
];

// Editor model of a template, in the current language (`t` from vue-i18n).
export const templateModel = (id, t) => {
  const build = BUILDERS[id];
  if (!build) return null;
  const tt = key => t(`WHATSAPP_FLOWS.BUILDER.TEMPLATES.${id}.${key}`);
  const next = t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_NEXT');
  const submit = t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_SUBMIT');
  return { screens: build(tt, next, submit) };
};
