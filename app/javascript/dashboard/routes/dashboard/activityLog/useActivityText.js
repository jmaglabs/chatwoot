import { useI18n } from 'vue-i18n';
import { isDeletion } from 'dashboard/helper/auditlogHelper';
import { useAccount } from 'dashboard/composables/useAccount';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import { CALL_LOG_ROUTE } from '../callLog/callLog.routes';
import { ROUTES as FUNNEL_ROUTES } from '../crm/funnels/helpers/constants';
import { dayText } from '../crm/aiAgents/audit';
import {
  durationText,
  kindName,
  rowSummary,
} from '../crm/aiAgents/backgroundRuns';
import { GOOGLE_REVIEWS_ROUTE } from '../googleBusiness/googleBusiness.routes';
import { SOCIAL_ROUTES } from '../social/social.routes';
import { ACTIVITY_LOG_ROUTES } from './activityLog.routes';
import { ratingsQuery } from './filters';
import { useAuditText } from './useAuditText';

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const ICONS = {
  message_sent: 'i-lucide-message-circle',
  note_added: 'i-lucide-sticky-note',
  message_sent_on_phone: 'i-lucide-smartphone',
  conversation_event: 'i-lucide-message-square-dot',
  ai_replied: 'i-lucide-bot-message-square',
  ai_not_sent: 'i-lucide-message-square-off',
  ai_handoff: 'i-lucide-hand',
  ai_released: 'i-lucide-bot',
  case_opened: 'i-lucide-life-buoy',
  case_done: 'i-lucide-check',
  case_ask_customer: 'i-lucide-message-circle-question',
  case_escalate: 'i-lucide-hand',
  case_close: 'i-lucide-circle-check',
  case_stopped_waiting: 'i-lucide-timer-off',
  reminder_created: 'i-lucide-alarm-clock',
  macro_run: 'i-lucide-zap',
  chatbot_run: 'i-lucide-workflow',
  task_created: 'i-lucide-square-plus',
  task_moved: 'i-lucide-arrow-right-left',
  task_won: 'i-lucide-trophy',
  task_lost: 'i-lucide-circle-x',
  lead_marked: 'i-lucide-user-star',
  lead_unmarked: 'i-lucide-user-minus',
  lead_status_changed: 'i-lucide-list-checks',
  lead_temperature_changed: 'i-lucide-thermometer',
  followup_started: 'i-lucide-play',
  followup_ended: 'i-lucide-flag',
  campaign_started: 'i-lucide-megaphone',
  contact_note: 'i-lucide-notebook-pen',
  post_created: 'i-lucide-image',
  story_created: 'i-lucide-circle-dashed',
  comment_replied: 'i-lucide-messages-square',
  comment_automation: 'i-lucide-messages-square',
  google_review_replied: 'i-lucide-star',
  google_review_edited: 'i-lucide-star',
  google_review_deleted: 'i-lucide-star',
  google_review_approved: 'i-lucide-star',
  google_review_refused: 'i-lucide-star',
  google_review_ai_replied: 'i-lucide-star',
  ai_create_reminder: 'i-lucide-alarm-clock',
  ai_add_label: 'i-lucide-tag',
  suggestion_approved: 'i-lucide-thumbs-up',
  suggestion_rejected: 'i-lucide-thumbs-down',
  ai_team_approved: 'i-lucide-thumbs-up',
  ai_team_rejected: 'i-lucide-thumbs-down',
  ai_team_settings: 'i-lucide-settings-2',
};
const DELETION_ICON = 'i-lucide-trash-2';
const TYPE_ICONS = {
  service: 'i-lucide-message-circle',
  calls: 'i-lucide-phone',
  sales: 'i-lucide-square-kanban',
  ai_work: 'i-lucide-sparkles',
  social: 'i-lucide-share-2',
  settings: 'i-lucide-settings-2',
};

const CALL_KEYS = {
  completed: { inbound: 'ANSWERED', outbound: 'MADE' },
  missed: { inbound: 'MISSED', outbound: 'NO_ANSWER' },
  rejected: { inbound: 'REJECTED', outbound: 'REJECTED_BY_CONTACT' },
  failed: { inbound: 'FAILED', outbound: 'FAILED' },
};
const callIcon = ({ channel, direction, status }) => {
  if (channel === 'video') return 'i-lucide-video';
  if (status !== 'completed') return 'i-lucide-phone-missed';
  return direction === 'inbound'
    ? 'i-lucide-phone-incoming'
    : 'i-lucide-phone-outgoing';
};
const iconOf = ({ kind, type, data }) => {
  if (kind === 'call') return callIcon(data);
  if (kind === 'audit' && isDeletion(data.audit)) return DELETION_ICON;
  return ICONS[kind] || TYPE_ICONS[type];
};

// Rows of the same kind, one after the other, by the same person in the same
// place are told in one line: "Enviou 5 mensagens ao cliente".
const COUNTED = [
  'message_sent',
  'note_added',
  'message_sent_on_phone',
  'ai_replied',
  'contact_note',
  'comment_replied',
  'comment_automation',
];
const placeOf = ({ data }) =>
  data.conversation_id || data.contact_id || `${data.inbox_name}${data.name}`;
const sameRow = (a, b) =>
  a.kind === b.kind &&
  a.actor?.type === b.actor?.type &&
  a.actor?.id === b.actor?.id &&
  a.actor?.name === b.actor?.name &&
  placeOf(a) === placeOf(b);

// events, newest first => the same ones with the count of what each line tells.
export const countedEvents = events =>
  events.reduce((list, event) => {
    const last = list[list.length - 1];
    if (last && COUNTED.includes(event.kind) && sameRow(last, event)) {
      last.count += 1;
    } else {
      list.push({ ...event, count: 1 });
    }
    return list;
  }, []);

const AI_RATINGS = ['daily_audit', 'audit_on_demand'];
const FAILURES = [
  ({ kind }) => kind === 'ai_not_sent',
  ({ data }) => data.status === 'failed',
  ({ kind, data }) => kind === 'ai_background' && data.status === 'error',
];

// How a row of the activity log is told: who, what, where and the link to it.
export const useActivityText = () => {
  const { t, te, locale } = useI18n();
  const { accountScopedRoute } = useAccount();
  const { originText, valueText, lostReasonText, autoReasonText } =
    useLeadMark();
  const { loadNames, auditText, auditActor, changedText } = useAuditText();

  // A code with the label of its screen, or as it is when unknown.
  const labelOr = (key, fallback) => (te(key) ? t(key) : fallback);
  const codeText = (prefix, code, suffix = '') =>
    code && labelOr(`${prefix}.${String(code).toUpperCase()}${suffix}`, code);

  const dateTime = value =>
    value &&
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    }).format(new Date(value));

  const moveText = (from, to) =>
    from && to ? t('ACTIVITY_LOG.WHERE.MOVE', { from, to }) : to;

  const teamAgent = kind => codeText('CRM_AI_TEAM.AGENTS', kind, '.NAME');

  const actorName = ({ actor, data }) => {
    if (!actor) return '';
    if (actor.type === 'ai') {
      return (
        teamAgent(data.agent_kind) || actor.name || t('ACTIVITY_LOG.ACTOR.AI')
      );
    }
    if (actor.type === 'automation') {
      return actor.name || t('ACTIVITY_LOG.ACTOR.AUTOMATION');
    }
    if (actor.name) return actor.name;
    return data.audit ? auditActor(data.audit) : t('ACTIVITY_LOG.ACTOR.TEAM');
  };

  // The small tag after a name that is not of a person.
  const actorTag = ({ actor }, name) => {
    const tags = {
      ai: t('ACTIVITY_LOG.ACTOR.AI'),
      automation: t('ACTIVITY_LOG.ACTOR.AUTOMATION'),
    };
    const tag = tags[actor?.type] || '';
    return tag === name ? '' : tag;
  };

  const ratedText = ({ conversations, calls, date, work }) => {
    const parts = [
      conversations &&
        t(
          'ACTIVITY_LOG.RATED.CONVERSATIONS',
          { n: conversations },
          conversations
        ),
      calls && t('ACTIVITY_LOG.RATED.CALLS', { n: calls }, calls),
    ].filter(Boolean);
    const what =
      parts.length > 1
        ? t('ACTIVITY_LOG.RATED.BOTH', {
            conversations: parts[0],
            calls: parts[1],
          })
        : parts[0];
    return work === 'daily_audit' && date
      ? t('ACTIVITY_LOG.RATED.DAY', {
          what,
          day: dayText(date, locale.value, {
            day: '2-digit',
            month: '2-digit',
          }),
        })
      : t('ACTIVITY_LOG.RATED.PERIOD', { what });
  };
  const hasRatings = ({ kind, data }) =>
    kind === 'ai_background' &&
    AI_RATINGS.includes(data.work) &&
    Boolean(data.conversations || data.calls);

  const backgroundText = event => {
    const { data } = event;
    if (hasRatings(event)) return ratedText(data);
    if (data.status !== 'ok') return kindName(t, data.work);
    return rowSummary(t, {
      kind: data.work,
      status: data.status,
      items_processed: data.processed,
      items_created: data.created,
    });
  };

  const callText = ({ channel, direction, status }) => {
    if (channel === 'video') {
      return status === 'completed'
        ? t('ACTIVITY_LOG.CALLS.VIDEO')
        : t('ACTIVITY_LOG.CALLS.VIDEO_NO_ANSWER');
    }
    const key = CALL_KEYS[status]?.[direction] || 'FAILED';
    return t(`ACTIVITY_LOG.CALLS.${key}`);
  };

  // A ready text starts with the name that the line above already has:
  // "Maria entrou na conta" => "Entrou na conta".
  const withoutActor = (text, name) => {
    if (!name || !text.startsWith(`${name} `)) return text;
    const rest = text.slice(name.length + 1);
    return rest.charAt(0).toUpperCase() + rest.slice(1);
  };

  const kindText = event => {
    const { kind, data, count = 1 } = event;
    const name =
      kind === 'chatbot_run' && !data.name ? `${kind}_deleted` : kind;
    const key = `ACTIVITY_LOG.KINDS.${name.toUpperCase()}`;
    if (!te(key)) return t('ACTIVITY_LOG.OTHER_KIND');
    return t(
      key,
      {
        n: count,
        title: data.title || data.task_title || '–',
        name: data.name || '–',
        contact: data.contact_name || t('ACTIVITY_LOG.WHERE.NO_NAME'),
        agent: teamAgent(data.agent_kind) || t('ACTIVITY_LOG.ACTOR.AI'),
      },
      count
    );
  };

  const titleOf = (event, name) => {
    const { kind, data } = event;
    if (kind === 'audit') return withoutActor(auditText(data.audit), name);
    if (kind === 'conversation_event') return withoutActor(data.text, name);
    if (kind === 'call') return callText(data);
    if (kind === 'ai_background') return backgroundText(event);
    return kindText(event);
  };

  const conversationPlace = ({
    conversation_id: id,
    contact_name,
    inbox_name,
  }) =>
    id
      ? [t('ACTIVITY_LOG.WHERE.CONVERSATION', { id }), contact_name, inbox_name]
      : [];

  const leadChange = (field, data) => [
    moveText(valueText(field, data.from), valueText(field, data.to)),
    data.reason?.startsWith('auto_')
      ? autoReasonText(data.reason)
      : data.reason && lostReasonText(data.reason, data.reason_text),
    data.task_title &&
      t('ACTIVITY_LOG.WHERE.FROM_CARD', { title: data.task_title }),
  ];

  const googleReview = data => [
    data.profile_title,
    !data.confirmed && t('ACTIVITY_LOG.WHERE.NOT_CONFIRMED'),
  ];

  const DETAILS = {
    call: data => [
      data.contact_name,
      data.inbox_name,
      data.status === 'completed' && durationText(t, data.duration_seconds),
      t('ACTIVITY_LOG.WHERE.CALL', { id: data.display_id }),
    ],
    ai_not_sent: data => [
      codeText('CRM_AI_RUNS.CODES', data.problem, '.WHAT'),
      ...conversationPlace(data),
    ],
    ai_handoff: data => [
      codeText('CRM_AI_AGENTS.REASONS', data.reason),
      ...conversationPlace(data),
    ],
    reminder_created: data => [
      t('ACTIVITY_LOG.WHERE.REMIND_AT', { when: dateTime(data.remind_at) }),
      ...conversationPlace(data),
    ],
    chatbot_run: data => [
      codeText('ACTIVITY_LOG.CHATBOT_STATUS', data.status),
      ...conversationPlace(data),
    ],
    lead_marked: data => [
      originText(data.origin, data.origin !== 'manual' && data.origin_name),
    ],
    lead_status_changed: data => leadChange('status', data),
    lead_temperature_changed: data => leadChange('temperature', data),
    followup_started: data => [
      data.reason &&
        labelOr(`CRM_FOLLOWUPS.START_REASONS.${data.reason}`, data.reason),
      ...conversationPlace(data),
    ],
    followup_ended: data => [
      data.reason &&
        labelOr(`CRM_FOLLOWUPS.END_REASONS.${data.reason}`, data.reason),
      ...conversationPlace(data),
    ],
    campaign_started: data => [
      t('ACTIVITY_LOG.CAMPAIGN_COUNT', { n: data.count }, data.count),
    ],
    ai_background: data => [
      data.status === 'error' && t('ACTIVITY_LOG.FAILED'),
      data.status === 'skipped' && t('ACTIVITY_LOG.SKIPPED'),
      data.status === 'running' && t('ACTIVITY_LOG.RUNNING'),
    ],
    suggestion_approved: data => [
      codeText('ACTIVITY_LOG.SUGGESTION', data.suggestion_kind),
      data.title,
    ],
    suggestion_rejected: data => [
      codeText('ACTIVITY_LOG.SUGGESTION', data.suggestion_kind),
      data.title,
    ],
    comment_replied: data => [data.inbox_name],
    comment_automation: data => [
      t('ACTIVITY_LOG.WHERE.AUTOMATION', { name: data.name }),
      data.inbox_name,
    ],
    google_review_replied: googleReview,
    google_review_edited: googleReview,
    google_review_deleted: googleReview,
    google_review_approved: googleReview,
    google_review_refused: googleReview,
    google_review_ai_replied: googleReview,
    audit: ({ audit }) => [
      changedText(audit),
      audit.audited_changes?.confirmed === false &&
        t('ACTIVITY_LOG.WHERE.NOT_CONFIRMED'),
      audit.auditable_type === 'CrmTask' && audit.names?.contact_id,
      audit.auditable_type === 'CrmTask' && audit.names?.funnel_id,
      audit.location || audit.remote_address,
    ],
  };

  const publication = data => [
    codeText('ACTIVITY_LOG.PUBLICATION', data.status),
    data.status === 'scheduled' &&
      t('ACTIVITY_LOG.WHERE.SCHEDULED', { when: dateTime(data.scheduled_at) }),
  ];

  const detailsOf = event => {
    const { kind, type, data } = event;
    if (DETAILS[kind]) return DETAILS[kind](data);
    if (kind.startsWith('task_')) {
      return [data.funnel_name, moveText(data.from, data.to)];
    }
    if (type === 'social') return publication(data);
    if (kind.startsWith('ai_team_')) {
      return [
        data.summary,
        !kind.endsWith('_settings') &&
          data.status !== 'done' &&
          codeText('CRM_AI_TEAM.ACTIVITY.STATUSES', data.status),
        data.asked_by &&
          t('ACTIVITY_LOG.WHERE.ASKED_BY', { name: data.asked_by }),
      ];
    }
    return conversationPlace(data);
  };

  const ratingsLink = ({ work, date }) =>
    accountScopedRoute(
      ACTIVITY_LOG_ROUTES.RATINGS,
      {},
      ratingsQuery(work === 'daily_audit' && date)
    );

  const isWaiting = ({ kind, data }) =>
    kind === 'ai_team_proposal' && data.status === 'proposed';

  // Only a contact that still exists has a page.
  const auditLink = ({ auditable_type: type, auditable_id: id, auditable }) =>
    type === 'Contact' && auditable
      ? accountScopedRoute('contacts_edit', { contactId: id })
      : null;

  const linkOf = ({ type, kind, data }) => {
    if (kind === 'audit') return auditLink(data.audit);
    if (data.task_id) {
      return accountScopedRoute(FUNNEL_ROUTES.TASK, {
        funnelId: data.funnel_id,
        taskId: data.task_id,
      });
    }
    if (data.conversation_id) {
      return accountScopedRoute('inbox_conversation', {
        conversation_id: data.conversation_id,
      });
    }
    if (data.contact_id) {
      return accountScopedRoute('contacts_edit', {
        contactId: data.contact_id,
      });
    }
    if (kind === 'call') {
      return accountScopedRoute(
        CALL_LOG_ROUTE,
        {},
        { search: `#${data.display_id}` }
      );
    }
    if (type === 'social' && kind === 'post_created') {
      return accountScopedRoute(SOCIAL_ROUTES.POSTS);
    }
    if (type === 'social' && kind === 'story_created') {
      return accountScopedRoute(SOCIAL_ROUTES.STORIES);
    }
    if (kind.startsWith('google_review_')) {
      return accountScopedRoute(GOOGLE_REVIEWS_ROUTE);
    }
    return null;
  };

  const describe = event => {
    const name = actorName(event);
    return {
      id: event.id,
      at: event.at,
      icon: iconOf(event),
      failed: FAILURES.some(check => check(event)),
      name,
      tag: actorTag(event, name),
      title: titleOf(event, name),
      details: detailsOf(event).filter(Boolean),
      link: linkOf(event),
      ratings: hasRatings(event) ? ratingsLink(event.data) : null,
      proposal: isWaiting(event)
        ? accountScopedRoute(
            ACTIVITY_LOG_ROUTES.AI_TEAM,
            {},
            { situacao: 'proposed' }
          )
        : null,
    };
  };

  return { describe, loadNames };
};
